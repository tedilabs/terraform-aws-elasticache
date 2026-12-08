mock_provider "aws" {}
mock_provider "telemetry" {}

variables {
  name           = "default-user-test"
  resource_group = { enabled = false }
  telemetry      = { enabled = false }
}

run "redis_creates_with_default_user" {
  command = plan
  variables {
    engine = "redis"
  }
  assert {
    condition     = aws_elasticache_user_group.this.user_ids == toset(["default"])
    error_message = "A REDIS user group must be created with the AWS default user."
  }
}

run "valkey_creates_without_default_user" {
  command = plan
  assert {
    condition     = aws_elasticache_user_group.this.user_ids == null
    error_message = "A VALKEY user group must be created without any user."
  }
}

run "redis_rejects_default_in_users" {
  command = plan
  variables {
    engine = "redis"
    users  = ["default", "app"]
  }
  expect_failures = [var.users]
}

run "redis_associates_other_users" {
  command = plan
  variables {
    engine = "redis"
    users  = ["app"]
  }
  assert {
    condition     = keys(aws_elasticache_user_group_association.this) == ["app"]
    error_message = "A REDIS user group must associate the users other than the default user."
  }
}
