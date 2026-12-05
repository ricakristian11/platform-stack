locals {
  alb_ports = var.enable_https ? [80, 443] : [80]

  # One rule per (port, CIDR). Keys come from inputs, so they are known at plan time.
  alb_ingress = {
    for pair in setproduct(local.alb_ports, var.alb_ingress_cidrs) :
    "${pair[0]}-${pair[1]}" => { port = pair[0], cidr = pair[1] }
  }

  # for_each needs strings; ports arrive as numbers.
  app_ports        = toset([for p in var.app_ports : tostring(p)])
  app_egress_ports = toset([for p in var.app_egress_tcp_ports : tostring(p)])
}

# The VPC's default security group allows all traffic between its members.
# Adopting it with no rules means nothing can use it by accident.
resource "aws_default_security_group" "locked" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${local.name}-default-unused" }
}

# ---------- ALB ----------
resource "aws_security_group" "alb" {
  name        = "${local.name}-alb"
  description = "Internet-facing load balancer"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-alb-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb" {
  for_each = local.alb_ingress

  security_group_id = aws_security_group.alb.id
  description       = "Port ${each.value.port} from ${each.value.cidr}"
  cidr_ipv4         = each.value.cidr
  from_port         = each.value.port
  to_port           = each.value.port
  ip_protocol       = "tcp"
}

# The ALB only ever needs to reach the tasks, so that is all it may reach.
resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  for_each = local.app_ports

  security_group_id            = aws_security_group.alb.id
  description                  = "To tasks on port ${each.value}"
  referenced_security_group_id = aws_security_group.app.id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
}

# ---------- tasks ----------
resource "aws_security_group" "app" {
  name        = "${local.name}-app"
  description = "ECS tasks: reachable from the load balancer only"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${local.name}-app-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  for_each = local.app_ports

  security_group_id            = aws_security_group.app.id
  description                  = "Port ${each.value} from the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = tonumber(each.value)
  to_port                      = tonumber(each.value)
  ip_protocol                  = "tcp"
}

# Outbound is limited to the ports tasks need (443 by default: image pulls,
# logs, secrets). DNS to the VPC resolver is not filtered by security groups.
#
# Accepted finding: the destination is 0.0.0.0/0 because, without a NAT gateway
# or VPC endpoints (docs/adr/0001), ECR, CloudWatch Logs and Secrets Manager are
# reached on their public endpoints. The port list is the control.
#trivy:ignore:AVD-AWS-0104
resource "aws_vpc_security_group_egress_rule" "app" {
  for_each = local.app_egress_ports

  security_group_id = aws_security_group.app.id
  description       = "Outbound TCP ${each.value}"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = tonumber(each.value)
  to_port           = tonumber(each.value)
  ip_protocol       = "tcp"
}
