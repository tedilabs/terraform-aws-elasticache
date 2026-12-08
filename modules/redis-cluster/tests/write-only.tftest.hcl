mock_provider "aws" {
  mock_data "aws_elasticache_subnet_group" {
    defaults = {
      vpc_id = "vpc-0123456789abcdef0"
    }
  }
}
mock_provider "telemetry" {}

variables {
  name                   = "write-only-test"
  region                 = "ap-northeast-2"
  resource_group         = { enabled = false }
  telemetry              = { enabled = false }
  subnet_group           = "existing-cache-subnets"
  node_instance_type     = "cache.t4g.micro"
  engine                 = { type = "valkey", version = "8.0" }
  encryption_in_transit  = { enabled = true }
  default_security_group = { enabled = false }
  password_wo            = "wo-test-secret-original"
  password_wo_version    = 1
}

run "write_only_create" {
  command = apply
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 1
    error_message = "Unexpected authentication configuration for write_only_create."
  }
}

run "secret_change_without_revision" {
  command = plan
  variables {
    password_wo = "wo-test-secret-rotated"
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 1
    error_message = "Unexpected authentication configuration for secret_change_without_revision."
  }
}

run "revision_rotation" {
  command = apply
  variables {
    password_wo         = "wo-test-secret-rotated"
    password_wo_version = 2
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 2
    error_message = "Unexpected authentication configuration for revision_rotation."
  }
}

run "finalize_with_set" {
  command = apply
  variables {
    password_wo              = "wo-test-secret-rotated"
    password_wo_version      = 3
    password_update_strategy = "SET"
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 3 && aws_elasticache_replication_group.this.auth_token_update_strategy == "SET"
    error_message = "Unexpected authentication configuration for finalize_with_set."
  }
}

run "delete_to_rbac" {
  command = apply
  variables {
    password_wo              = null
    password_wo_version      = null
    password_update_strategy = "DELETE"
    user_groups              = ["application-users"]
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token == null && aws_elasticache_replication_group.this.auth_token_wo == null && aws_elasticache_replication_group.this.auth_token_wo_version == null && aws_elasticache_replication_group.this.auth_token_update_strategy == "DELETE" && aws_elasticache_replication_group.this.user_group_ids == toset(["application-users"])
    error_message = "Unexpected authentication configuration for delete_to_rbac."
  }
}

run "reject_zero_revision" {
  command = plan
  variables {
    password_wo_version = 0
  }
  expect_failures = [var.password_wo_version]
}

run "reject_negative_revision" {
  command = plan
  variables {
    password_wo_version = -1
  }
  expect_failures = [var.password_wo_version]
}

run "reject_fractional_revision" {
  command = plan
  variables {
    password_wo_version = 1.5
  }
  expect_failures = [var.password_wo_version]
}

run "reject_empty_secret" {
  command = plan
  variables {
    password_wo = ""
  }
  expect_failures = [var.password_wo]
}

run "reject_short_secret" {
  command = plan
  variables {
    password_wo = "too-short"
  }
  expect_failures = [var.password_wo]
}

run "reject_long_secret" {
  command = plan
  variables {
    password_wo = join("", [for i in range(129) : "x"])
  }
  expect_failures = [var.password_wo]
}

run "reject_missing_secret" {
  command = plan
  variables {
    password_wo = null
  }
  expect_failures = [var.password_wo]
}

run "reject_missing_revision" {
  command = plan
  variables {
    password_wo_version = null
  }
  expect_failures = [var.password_wo]
}

run "reject_legacy_conflict" {
  command = plan
  variables {
    password = "legacy-test-secret"
  }
  expect_failures = [var.password_wo_version]
}

run "reject_missing_tls" {
  command = plan
  variables {
    encryption_in_transit = { enabled = false }
  }
  expect_failures = [var.password_wo_version]
}

run "reject_user_groups" {
  command = plan
  variables {
    user_groups = ["application-users"]
  }
  expect_failures = [var.password_wo_version]
}

run "reject_delete_with_secret" {
  command = plan
  variables {
    password_update_strategy = "DELETE"
  }
  expect_failures = [var.password_update_strategy]
}

run "legacy_password" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    password            = "legacy-test-secret"
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token == "legacy-test-secret" && aws_elasticache_replication_group.this.auth_token_update_strategy == "ROTATE"
    error_message = "Unexpected authentication configuration for legacy_password."
  }
}

run "no_password" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
  }
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token == null && aws_elasticache_replication_group.this.auth_token_update_strategy == null
    error_message = "Unexpected authentication configuration for no_password."
  }
}

run "legacy_before_migration" {
  command = apply
  variables {
    password_wo         = null
    password_wo_version = null
    password            = "legacy-migration-secret"
  }
}

run "legacy_to_write_only_plan" {
  command = plan
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 1
    error_message = "Migration must select write-only credentials."
  }
}

run "legacy_to_write_only_apply" {
  command = apply
  assert {
    condition     = aws_elasticache_replication_group.this.auth_token_wo_version == 1
    error_message = "Migration must retain the write-only revision."
  }
}
