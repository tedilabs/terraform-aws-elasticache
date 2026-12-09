mock_provider "aws" {
  mock_data "aws_elasticache_subnet_group" {
    defaults = {
      vpc_id = "vpc-0123456789abcdef0"
    }
  }
}
mock_provider "telemetry" {}

variables {
  name                = "write-only-test"
  id                  = "write-only-test"
  region              = "ap-northeast-2"
  resource_group      = { enabled = false }
  telemetry           = { enabled = false }
  authentication      = { mode = "password" }
  password_wo         = "wo-test-secret-original"
  password_wo_version = 1
}

run "write_only_create" {
  command = apply
  assert {
    condition     = aws_elasticache_user.this.passwords_wo_version == 1 && length(aws_elasticache_user.this.authentication_mode) == 0
    error_message = "Write-only authentication must omit the entire authentication_mode block."
  }
}

run "secret_change_without_revision" {
  command = plan
  variables {
    password_wo = "wo-test-secret-rotated"
  }
  assert {
    condition     = aws_elasticache_user.this.passwords_wo_version == 1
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
    condition     = aws_elasticache_user.this.passwords_wo_version == 2
    error_message = "Unexpected authentication configuration for revision_rotation."
  }
}

run "transition_to_iam" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "iam" }
    id                  = "valkey-write-only-test"
  }
  expect_failures = [var.id]
}

run "transition_to_iam_with_stable_id" {
  command = apply
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "iam" }
  }
  assert {
    condition     = aws_elasticache_user.this.authentication_mode[0].type == "iam"
    error_message = "Unexpected authentication configuration for transition_to_iam_with_stable_id."
  }
}

run "transition_from_iam_to_write_only" {
  command = apply
  assert {
    condition     = aws_elasticache_user.this.passwords_wo_version == 1
    error_message = "Password mode must accept write-only credentials after IAM mode."
  }
}

run "redis_no_password" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    engine              = "redis"
    authentication      = { mode = "no-password-required" }
  }
  assert {
    condition     = aws_elasticache_user.this.authentication_mode[0].type == "no-password-required"
    error_message = "Unexpected authentication configuration for redis_no_password."
  }
}

run "valkey_no_password_rejected" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "no-password-required" }
  }
  expect_failures = [var.authentication]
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
    authentication      = { mode = "iam" }
  }
  expect_failures = [var.password_wo]
}

run "reject_legacy_conflict" {
  command = plan
  variables {
    authentication = { mode = "password", passwords = ["legacy-test-secret"] }
  }
  expect_failures = [var.authentication]
}

run "reject_wo_iam" {
  command = plan
  variables {
    engine         = "redis"
    authentication = { mode = "iam" }
  }
  expect_failures = [var.authentication]
}

run "reject_wo_no_password_required" {
  command = plan
  variables {
    engine         = "redis"
    authentication = { mode = "no-password-required" }
  }
  expect_failures = [var.authentication]
}

run "legacy_1_passwords" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "password", passwords = ["legacy-test-secret"] }
  }
  assert {
    condition     = length(aws_elasticache_user.this.authentication_mode[0].passwords) == 1
    error_message = "Unexpected authentication configuration for legacy_1_passwords."
  }
}

run "legacy_2_passwords" {
  command = plan
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "password", passwords = ["legacy-test-secret", "legacy-test-secret-two"] }
  }
  assert {
    condition     = length(aws_elasticache_user.this.authentication_mode[0].passwords) == 2
    error_message = "Unexpected authentication configuration for legacy_2_passwords."
  }
}

# Mock providers cannot populate an omitted nested block. Verify metadata with
# the legacy block and separately verify the absent-block write-only case.
run "metadata_from_provider" {
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "password", passwords = ["legacy-test-secret"] }
  }
  state_key = "metadata_from_provider"
  command   = apply
  assert {
    condition     = output.authentication.mode == "password" && output.authentication.password_count == 1
    error_message = "Unexpected authentication configuration for metadata_from_provider."
  }
  override_resource {
    target = aws_elasticache_user.this
    values = {
      authentication_mode = { password_count = 1 }
    }
  }
}

run "absent_metadata" {
  state_key = "absent_metadata"
  command   = apply
  assert {
    condition     = output.authentication.mode == null && output.authentication.password_count == null
    error_message = "Unexpected authentication configuration for absent_metadata."
  }
}

run "legacy_before_migration" {
  command = apply
  variables {
    password_wo         = null
    password_wo_version = null
    authentication      = { mode = "password", passwords = ["legacy-migration-secret"] }
  }
}

run "legacy_to_write_only_plan" {
  command = plan
  assert {
    condition     = aws_elasticache_user.this.passwords_wo_version == 1
    error_message = "Migration must select write-only credentials."
  }
}

run "legacy_to_write_only_apply" {
  command = apply
  assert {
    condition     = aws_elasticache_user.this.passwords_wo_version == 1
    error_message = "Migration must retain the write-only revision."
  }
}
