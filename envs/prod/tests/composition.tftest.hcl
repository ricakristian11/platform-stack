# Plans the whole environment against a mocked AWS provider: no credentials,
# no cost. Catches wiring mistakes between the modules before a real plan.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_data "aws_region" {
    defaults = {
      region = "us-east-1"
    }
  }

  mock_data "aws_availability_zones" {
    defaults = {
      names = ["us-east-1a", "us-east-1b", "us-east-1c"]
    }
  }

  mock_data "aws_ecr_image" {
    defaults = {
      image_uri = "123456789012.dkr.ecr.us-east-1.amazonaws.com/platform-stack/mock@sha256:0000000000000000000000000000000000000000000000000000000000000000"
    }
  }

  mock_data "aws_acm_certificate" {
    defaults = {
      arn = "arn:aws:acm:us-east-1:123456789012:certificate/11111111-2222-3333-4444-555555555555"
    }
  }

  mock_data "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:platform-stack-mock/api/VENDOR_KEY-AbCdEf"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/mock"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:us-east-1:123456789012:log-group:mock"
    }
  }

  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/mock/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_listener" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/mock/0123456789abcdef/0123456789abcdef"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/mock/0123456789abcdef"
    }
  }

  mock_resource "aws_ecs_cluster" {
    defaults = {
      arn = "arn:aws:ecs:us-east-1:123456789012:cluster/mock"
    }
  }

  mock_resource "aws_ecs_task_definition" {
    defaults = {
      arn = "arn:aws:ecs:us-east-1:123456789012:task-definition/mock:1"
    }
  }

  mock_resource "aws_secretsmanager_secret" {
    defaults = {
      arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:mock-AbCdEf"
    }
  }
}

# A prod that passes its own advisory checks: HTTPS on, two tasks per service.
variables {
  certificate_domain = "app.example.com"

  services = {
    api = {
      image_tag         = "1.0.0"
      priority          = 100
      path_patterns     = ["/*"]
      generated_secrets = ["API_TOKEN"]
      desired_count     = 2
    }
    notes = {
      image_tag     = "0.1.0"
      priority      = 90
      path_patterns = ["/notes/*"]
      port          = 3000
      desired_count = 2
    }
  }
}

run "two_services_share_one_environment" {
  command = plan

  assert {
    condition     = join(",", sort(keys(module.service))) == "api,notes"
    error_message = "every entry in services must become a service"
  }

  assert {
    condition     = module.service["api"].log_group_name == "/ecs/platform-stack-prod/api"
    error_message = "log groups must sit under the prefix the CI role is fenced to"
  }
}

run "empty_environment_still_plans" {
  command = plan

  variables {
    services = {}
  }

  assert {
    condition     = length(module.service) == 0
    error_message = "an environment with no services must still plan (load balancer only)"
  }
}

run "https_when_a_certificate_domain_is_set" {
  command = plan

  assert {
    condition     = module.cluster.https_enabled == true
    error_message = "setting certificate_domain must turn HTTPS on"
  }
}

run "warns_when_prod_is_http_only" {
  command = plan

  variables {
    certificate_domain = null
  }

  expect_failures = [check.prod_serves_https]
}

run "warns_when_a_service_has_one_task" {
  command = plan

  variables {
    services = {
      api = { image_tag = "1.0.0", priority = 100, path_patterns = ["/*"], desired_count = 1 }
    }
  }

  expect_failures = [check.prod_services_are_redundant]
}

run "external_secrets_are_looked_up_by_name" {
  command = plan

  variables {
    services = {
      api = {
        image_tag        = "1.0.0"
        priority         = 100
        path_patterns    = ["/*"]
        desired_count    = 2
        external_secrets = { VENDOR_KEY = "platform-stack-mock/api/VENDOR_KEY" }
      }
    }
  }

  assert {
    condition     = data.aws_secretsmanager_secret.external["api/VENDOR_KEY"].name == "platform-stack-mock/api/VENDOR_KEY"
    error_message = "external secrets must be resolved from the name in the manifest"
  }

  assert {
    condition     = join(",", keys(module.service["api"].secret_arns)) == "VENDOR_KEY"
    error_message = "the service must receive the external secret under its environment variable name"
  }
}

run "rejects_duplicate_priorities" {
  command = plan

  variables {
    services = {
      a = { image_tag = "1", priority = 100, path_patterns = ["/a/*"] }
      b = { image_tag = "1", priority = 100, path_patterns = ["/b/*"] }
    }
  }

  expect_failures = [var.services]
}

run "rejects_unroutable_service" {
  command = plan

  variables {
    services = {
      a = { image_tag = "1", priority = 100 }
    }
  }

  expect_failures = [var.services]
}
