# Runs with a mocked AWS provider: no credentials, no cost.
mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  # Other resources validate these as ARNs, so the mock must return real-looking ones.
  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:us-east-1:123456789012:log-group:/vpc/test/flow-logs"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/test-flow-logs"
    }
  }
}

variables {
  project        = "test"
  vpc_cidr       = "10.0.0.0/16"
  public_subnets = { a = "10.0.1.0/24", b = "10.0.2.0/24" }
  app_ports      = [8080, 9000]
}

run "subnets_spread_across_azs" {
  command = plan

  assert {
    condition     = length(aws_subnet.public) == 2
    error_message = "expected exactly two public subnets"
  }

  assert {
    condition     = aws_subnet.public["a"].availability_zone == "us-east-1a" && aws_subnet.public["b"].availability_zone == "us-east-1b"
    error_message = "each subnet key must map to its own AZ"
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : s.map_public_ip_on_launch == false])
    error_message = "subnets must not hand out public IPs by default"
  }
}

run "http_only_by_default" {
  command = plan

  assert {
    condition     = join(",", keys(aws_vpc_security_group_ingress_rule.alb)) == "80-0.0.0.0/0"
    error_message = "without HTTPS the ALB should accept port 80 only"
  }
}

run "https_opens_443" {
  command = plan

  variables {
    enable_https = true
  }

  assert {
    condition     = contains(keys(aws_vpc_security_group_ingress_rule.alb), "443-0.0.0.0/0")
    error_message = "enable_https must open 443 on the ALB"
  }
}

run "alb_ingress_can_be_narrowed" {
  command = plan

  variables {
    alb_ingress_cidrs = ["203.0.113.7/32"]
  }

  assert {
    condition     = aws_vpc_security_group_ingress_rule.alb["80-203.0.113.7/32"].cidr_ipv4 == "203.0.113.7/32"
    error_message = "ALB ingress must follow alb_ingress_cidrs"
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.alb) == 1
    error_message = "narrowing ingress must not leave a world-open rule behind"
  }
}

run "tasks_reachable_from_alb_only" {
  command = plan

  assert {
    condition     = join(",", sort(keys(aws_vpc_security_group_ingress_rule.app_from_alb))) == "8080,9000"
    error_message = "one app ingress rule per service port"
  }

  assert {
    condition     = alltrue([for r in aws_vpc_security_group_ingress_rule.app_from_alb : r.cidr_ipv4 == null])
    error_message = "app ingress must reference the ALB security group, never a CIDR"
  }

  assert {
    condition     = join(",", sort(keys(aws_vpc_security_group_egress_rule.alb_to_app))) == "8080,9000"
    error_message = "the ALB may only send traffic to the service ports"
  }
}

run "task_egress_is_443_only_by_default" {
  command = plan

  assert {
    condition     = join(",", keys(aws_vpc_security_group_egress_rule.app)) == "443"
    error_message = "tasks should only have outbound 443 unless told otherwise"
  }
}

run "flow_logs_off_by_default" {
  command = plan

  assert {
    condition     = length(aws_flow_log.vpc) == 0 && length(aws_iam_role.flow) == 0
    error_message = "flow logs must be opt-in"
  }
}

run "flow_logs_on_with_boundary" {
  command = plan

  variables {
    flow_log_retention_days  = 14
    permissions_boundary_arn = "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
  }

  assert {
    condition     = aws_cloudwatch_log_group.flow[0].retention_in_days == 14
    error_message = "flow log retention must follow the variable"
  }

  assert {
    condition     = aws_iam_role.flow[0].permissions_boundary == "arn:aws:iam::123456789012:policy/platform-stack-task-boundary"
    error_message = "the flow-log role must carry the permissions boundary"
  }
}

run "rejects_bad_cidr" {
  command = plan

  variables {
    vpc_cidr = "not-a-cidr"
  }

  expect_failures = [var.vpc_cidr]
}

run "rejects_single_subnet" {
  command = plan

  variables {
    public_subnets = { a = "10.0.1.0/24" }
  }

  expect_failures = [var.public_subnets]
}

run "rejects_bad_retention" {
  command = plan

  variables {
    flow_log_retention_days = 10
  }

  expect_failures = [var.flow_log_retention_days]
}
