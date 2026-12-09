mock_provider "aws" {
  mock_data "aws_elasticache_subnet_group" {
    defaults = { vpc_id = "vpc-0123456789abcdef0" }
  }
}

mock_provider "telemetry" {}

variables {
  name               = "arn-test"
  region             = "us-east-1"
  telemetry          = { enabled = false }
  resource_group     = { enabled = false }
  engine             = { type = "valkey", version = "8.0" }
  node_instance_type = "cache.t4g.micro"
  subnet_group       = "example"
}

run "default_key" {
  command = plan
}

run "null_key" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = null }
  }
}

run "commercial_key" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws:kms:us-east-1:123456789012:key/12345678-1234-1234-1234-123456789012" }
  }
}

run "govcloud_key" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws-us-gov:kms:us-gov-west-1:123456789012:key/12345678-1234-1234-1234-123456789012" }
  }
}

run "china_key" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws-cn:kms:cn-north-1:123456789012:key/12345678-1234-1234-1234-123456789012" }
  }
}

run "alias_arn" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws:kms:us-east-1:123456789012:alias/example" }
  }
}

run "malformed" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws" }
  }

  expect_failures = [var.encryption_at_rest]
}

run "wrong_service" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws:s3:us-east-1:123456789012:key/example" }
  }

  expect_failures = [var.encryption_at_rest]
}

run "wrong_resource" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws:kms:us-east-1:123456789012:other/example" }
  }

  expect_failures = [var.encryption_at_rest]
}

run "empty_key" {
  command = plan

  variables {
    encryption_at_rest = { kms_key = "arn:aws:kms:us-east-1:123456789012:key/" }
  }

  expect_failures = [var.encryption_at_rest]
}
