mock_provider "aws" {
  mock_data "aws_elasticache_subnet_group" {
    defaults = { vpc_id = "vpc-0123456789abcdef0" }
  }
}

mock_provider "telemetry" {}

variables {
  name               = "preferred-azs-test"
  region             = "us-east-1"
  telemetry          = { enabled = false }
  resource_group     = { enabled = false }
  engine             = { type = "valkey", version = "8.0" }
  node_instance_type = "cache.t4g.micro"
  subnet_group       = "example"
}

run "shard_configurations" {
  command = plan

  variables {
    cluster_mode = {
      state      = "ENABLED"
      shard_size = 2
      replicas   = 1
      shard_configurations = [
        { id = "0001", slots = "0-8191", primary_availability_zone = "us-east-1a", secondary_availability_zones = ["us-east-1b"] },
        { id = "0002", slots = "8192-16383", primary_availability_zone = "us-east-1b", secondary_availability_zones = ["us-east-1a"] },
      ]
    }
  }

  assert {
    condition     = aws_elasticache_replication_group.this.preferred_cache_cluster_azs == null
    error_message = "`preferred_cache_cluster_azs` must not be set with `node_group_configuration`."
  }
}

run "preferred_availability_zones" {
  command = plan

  variables {
    node_size                    = 2
    preferred_availability_zones = ["us-east-1a", "us-east-1b"]
  }

  assert {
    condition     = aws_elasticache_replication_group.this.preferred_cache_cluster_azs == tolist(["us-east-1a", "us-east-1b"])
    error_message = "`preferred_cache_cluster_azs` must be set from `preferred_availability_zones`."
  }
}

run "preferred_availability_zones_with_shard_configurations" {
  command = plan

  variables {
    preferred_availability_zones = ["us-east-1a", "us-east-1b"]
    cluster_mode = {
      state      = "ENABLED"
      shard_size = 1
      shard_configurations = [
        { id = "0001", slots = "0-16383", primary_availability_zone = "us-east-1a", secondary_availability_zones = ["us-east-1b", "us-east-1c"] },
      ]
    }
  }

  expect_failures = [var.preferred_availability_zones]
}
