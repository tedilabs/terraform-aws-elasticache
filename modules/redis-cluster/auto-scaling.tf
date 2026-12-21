locals {
  # Engine versions, node type families and sizes supported by auto scaling.
  # https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/AutoScaling.html
  # The versions are in `{major} * 100 + {minor}`. Redis OSS 7.0.7 for data tiering
  # is checked as 7.0, because ElastiCache manages the patch version of Redis OSS 6.0
  # and later.
  auto_scaling_min_engine_versions = {
    "valkey" = 702
    "redis"  = local.is_data_tiering_type ? 700 : 600
  }
  auto_scaling_node_families = ["r8g", "r8gd", "r7g", "r7gd", "r6g", "r6gd", "r5", "m8g", "m7g", "m6g", "m5", "c8gn", "c7gn"]
  auto_scaling_node_sizes    = ["large", "xlarge", "2xlarge"]

  # Predefined metrics of target tracking scaling policies for each scalable dimension.
  # https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/AutoScaling-Scaling-Policies-Target.html
  # https://docs.aws.amazon.com/AmazonElastiCache/latest/dg/AutoScaling-Scaling-Policies-Replicas-Replicas.html
  auto_scaling_shard_metrics = {
    "PRIMARY_ENGINE_CPU" = "ElastiCachePrimaryEngineCPUUtilization"
    "DATABASE_MEMORY"    = "ElastiCacheDatabaseMemoryUsageCountedForEvictPercentage"
    "DATABASE_CAPACITY"  = "ElastiCacheDatabaseCapacityUsageCountedForEvictPercentage"
  }
  auto_scaling_replica_metrics = {
    "REPLICA_ENGINE_CPU" = "ElastiCacheReplicaEngineCPUUtilization"
  }
}


###################################################
# Auto Scaling of ElastiCache Cluster
###################################################

module "shard_auto_scaling" {
  source  = "tedilabs/misc/aws//modules/scalable-target"
  version = "~> 0.14.0"

  count = var.auto_scaling.shards.enabled ? 1 : 0

  region = var.region

  name = "${local.metadata.name}-shards"

  service_namespace  = "elasticache"
  resource_id        = "replication-group/${aws_elasticache_replication_group.this.id}"
  scalable_dimension = "elasticache:replication-group:NodeGroups"

  min_capacity = var.auto_scaling.shards.min_capacity
  max_capacity = var.auto_scaling.shards.max_capacity

  suspension = var.auto_scaling.shards.suspension

  target_tracking_policies = [
    for policy in var.auto_scaling.shards.target_tracking_policies : {
      name         = policy.name
      target_value = policy.target_value
      predefined_metric = (policy.metric != null
        ? {
          type = local.auto_scaling_shard_metrics[policy.metric]
        }
        : null
      )
      custom_metric              = policy.custom_metric
      custom_metric_data_queries = policy.custom_metric_data_queries
      scale_in                   = policy.scale_in
      scale_out                  = policy.scale_out
    }
  ]
  scheduled_actions = var.auto_scaling.shards.scheduled_actions

  resource_group = {
    enabled = false
  }
  module_tags_enabled = false

  tags = merge(
    local.module_tags,
    var.tags,
  )

  telemetry = {
    enabled = false
  }
}

module "replica_auto_scaling" {
  source  = "tedilabs/misc/aws//modules/scalable-target"
  version = "~> 0.14.0"

  count = var.auto_scaling.replicas.enabled ? 1 : 0

  region = var.region

  name = "${local.metadata.name}-replicas"

  service_namespace  = "elasticache"
  resource_id        = "replication-group/${aws_elasticache_replication_group.this.id}"
  scalable_dimension = "elasticache:replication-group:Replicas"

  min_capacity = var.auto_scaling.replicas.min_capacity
  max_capacity = var.auto_scaling.replicas.max_capacity

  suspension = var.auto_scaling.replicas.suspension

  target_tracking_policies = [
    for policy in var.auto_scaling.replicas.target_tracking_policies : {
      name         = policy.name
      target_value = policy.target_value
      predefined_metric = (policy.metric != null
        ? {
          type = local.auto_scaling_replica_metrics[policy.metric]
        }
        : null
      )
      custom_metric              = policy.custom_metric
      custom_metric_data_queries = policy.custom_metric_data_queries
      scale_in                   = policy.scale_in
      scale_out                  = policy.scale_out
    }
  ]
  scheduled_actions = var.auto_scaling.replicas.scheduled_actions

  resource_group = {
    enabled = false
  }
  module_tags_enabled = false

  tags = merge(
    local.module_tags,
    var.tags,
  )

  telemetry = {
    enabled = false
  }
}
