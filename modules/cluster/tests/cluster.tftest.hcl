# Runs with a mocked AWS provider: no credentials, no cost.
mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = {
      arn      = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/test-alb/0123456789abcdef"
      dns_name = "test-alb-123456789.us-east-1.elb.amazonaws.com"
    }
  }

  mock_resource "aws_lb_listener" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/test-alb/0123456789abcdef/0123456789abcdef"
    }
  }
}

variables {
  project               = "test"
  subnet_ids            = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
  alb_security_group_id = "sg-0123456789abcdef0"
}

run "http_only_without_certificate" {
  command = plan

  assert {
    condition     = length(aws_lb_listener.https) == 0
    error_message = "no HTTPS listener without a certificate"
  }

  assert {
    condition     = aws_lb_listener.http.default_action[0].type == "fixed-response"
    error_message = "the HTTP listener's default action must be a 404, not a backend"
  }

  assert {
    condition     = output.https_enabled == false
    error_message = "https_enabled must be false without a certificate"
  }
}

run "https_with_certificate" {
  command = plan

  variables {
    certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-2222-3333-4444-555555555555"
  }

  assert {
    condition     = aws_lb_listener.https[0].port == 443 && aws_lb_listener.https[0].protocol == "HTTPS"
    error_message = "a certificate must produce an HTTPS listener on 443"
  }

  assert {
    condition     = aws_lb_listener.https[0].ssl_policy == "ELBSecurityPolicy-TLS13-1-2-2021-06"
    error_message = "the default TLS policy must not allow anything older than TLS 1.2"
  }

  assert {
    condition     = aws_lb_listener.http.default_action[0].type == "redirect"
    error_message = "with a certificate, HTTP must redirect to HTTPS"
  }

  assert {
    condition     = aws_lb_listener.http.default_action[0].redirect[0].status_code == "HTTP_301"
    error_message = "the redirect must be permanent"
  }
}

run "load_balancer_hardening" {
  command = plan

  assert {
    condition     = aws_lb.main.drop_invalid_header_fields == true
    error_message = "the load balancer must drop invalid headers"
  }

  assert {
    condition     = aws_lb.main.internal == false && aws_lb.main.load_balancer_type == "application"
    error_message = "expected an internet-facing application load balancer"
  }
}

run "rejects_long_project_name" {
  command = plan

  variables {
    project = "this-project-name-is-far-too-long-for-an-alb"
  }

  expect_failures = [var.project]
}
