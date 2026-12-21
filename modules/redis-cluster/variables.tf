variable "region" {
  description = "(Optional) The region in which to create the module resources. If not provided, the module resources will be created in the provider's configured region."
  type        = string
  default     = null
  nullable    = true
}

variable "name" {
  description = "(Required) The name of the ElastiCache Redis cluster. The name is stored as a lowercase string."
  type        = string
  nullable    = false
}

variable "description" {
  description = "(Optional) The description of the ElastiCache Redis cluster. Defaults to `Managed by Terraform.`."
  type        = string
  default     = "Managed by Terraform."
  nullable    = false
}

variable "engine" {
  description = <<EOF
  (Required) A configuration for the cache engine of the ElastiCache Redis cluster. `engine` as defined below.
    (Required) `type` - A name of the cache engine to be used for the clusters in this replication group. Valid values are `redis` or `valkey`.
    (Required) `version` - The version number of Redis used for the ElastiCache Redis cluster.
  EOF
  type = object({
    type    = string
    version = string
  })
  nullable = false

  validation {
    condition     = contains(["redis", "valkey"], var.engine.type)
    error_message = "Valid values for `engine.type` are `redis` or `valkey`."
  }
}

variable "durability" {
  description = "(Optional) The durability setting for the replication group. Valid values are `default`, `async`, `sync`, and `disabled`. Defaults to `default`, which lets AWS determine the effective durability based on the engine version and cluster configuration. Enabling durability with `async` or `sync` requires Valkey 9.0 or later, cluster mode enabled, Multi-AZ, automatic failover, and at least one replica per shard. Global Datastores are not supported. AWS also restricts supported node types and placement. Changing this argument forces replacement with the current AWS provider."
  type        = string
  default     = "default"
  nullable    = false

  validation {
    condition     = contains(["default", "async", "sync", "disabled"], var.durability)
    error_message = "Valid values for `durability` are `default`, `async`, `sync`, or `disabled`."
  }
  validation {
    condition = (
      !contains(["async", "sync"], var.durability) || (
        var.engine.type == "valkey" &&
        try(tonumber(split(".", var.engine.version)[0]) >= 9, false) &&
        var.cluster_mode.state == "ENABLED" &&
        var.multi_az_enabled &&
        var.auto_failover_enabled &&
        !var.global_datastore.enabled &&
        (length(var.cluster_mode.shard_configurations) > 0
          ? alltrue([for shard in var.cluster_mode.shard_configurations : coalesce(shard.replicas, var.cluster_mode.replicas) >= 1])
          : var.cluster_mode.replicas >= 1
        )
      )
    )
    error_message = "Durability modes `async` and `sync` require Valkey 9.0 or later, cluster mode `ENABLED`, Multi-AZ, automatic failover, at least one replica per shard, and no Global Datastore."
  }
}

# INFO: https://docs.aws.amazon.com/AmazonElastiCache/latest/red-ug/CacheNodes.SupportedTypes.html
variable "node_instance_type" {
  description = "(Required) The instance type to be deployed for the ElastiCache Redis cluster."
  type        = string
  nullable    = false
}

variable "node_size" {
  description = "(Optional) The number of cache nodes (primary and replicas) for this ElastiCache Redis cluster will have. If Multi-AZ is enabled, this value must be at least 2. Updates will occur before other modifications. Defaults to `1`. Ignored when `cluster_mode.state` is `ENABLED`. In that case, use `cluster_mode.shard_size` and `cluster_mode.replicas` to specify the number of shards and replicas for the cluster."
  type        = number
  default     = 1
  nullable    = false

  validation {
    condition = alltrue([
      var.node_size >= 1
    ])
    error_message = "`node_size` should be greater than `0`."
  }
}

variable "cluster_mode" {
  description = <<EOF
  The configuration for cluster mode of the ElastiCache Redis cluster.
    (Optional) `state` - The state of cluster mode. Valid values are `ENABLED`, `DISABLED`, or `COMPATIBLE`. It enables replication across multiple shards for enhanced scalability and availability. Defaults to `DISABLED`.
     - `ENABLED` - Cluster mode enabled with multiple shards and replicas.
     - `DISABLED` - Cluster mode disabled with a single shard and optional replicas.
     - `COMPATIBLE` - Cluster mode enabled with a single shard and optional replicas. This mode allows for easier migration to cluster mode in the future by enabling cluster mode features while maintaining a single shard configuration.
    (Optional) `shard_size` - The number of shards in this cluster. Valid value is from `1` to `500`. Defaults to `3`. Changes after the cluster is created are ignored, because `auto_scaling` changes the number of shards outside of Terraform. To change the number of shards of an existing cluster, use `auto_scaling` or the ElastiCache console or API.
    (Optional) `replicas` - The number of replicas for each shard. Must be greater than or equal to `0`. The default AWS limit is `5`; higher values require a quota increase. Defaults to `2`. Without `shard_configurations`, changes after the cluster is created are ignored, because `auto_scaling` changes the number of replicas outside of Terraform. To change the number of replicas of an existing cluster, use `auto_scaling` or the ElastiCache console or API.
    (Optional) `shard_configurations` - A configurations for shard customization. Can be specified only if `shard_size` is set. Each block of `shard_configurations` as defined below.
       (Required) `id` - The ID for the shard. The shard ID is a 1 to 4 character alphanumeric string.
       (Required) `slots` - The keyspace for this shard. Format is start-end (e.g., 0-5460).
       (Optional) `replicas` - The number of replicas for this shard. If not provided, defaults to the value of `cluster_mode.replicas`.
       (Required) `primary_availability_zone` - Availability zone for the primary node in this shard.
       (Optional) `primary_outpost` - ARN of the Outpost for the primary node in this shard.
       (Required) `secondary_availability_zones` - A list of availability zones for replica nodes in this shard.
       (Optional) `secondary_outposts` - A list of ARNs of the Outposts for replica nodes in this shard.
  EOF
  type = object({
    state      = optional(string, "DISABLED")
    shard_size = optional(number, 3)
    replicas   = optional(number, 2)
    shard_configurations = optional(list(object({
      id       = string
      slots    = string
      replicas = optional(number)

      primary_availability_zone    = string
      primary_outpost              = optional(string)
      secondary_availability_zones = list(string)
      secondary_outposts           = optional(list(string))
    })), [])
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["ENABLED", "DISABLED", "COMPATIBLE"], var.cluster_mode.state)
    error_message = "Valid values for `state` are `ENABLED`, `DISABLED`, or `COMPATIBLE`."
  }
  validation {
    condition = alltrue([
      var.cluster_mode.shard_size >= 1,
      var.cluster_mode.shard_size <= 500,
    ])
    error_message = "The number of shards should be between `1` and `500`."
  }
  validation {
    condition     = var.cluster_mode.replicas >= 0
    error_message = "The number of replicas for each shard should be greater than or equal to `0`."
  }
}

variable "port" {
  description = "(Optional) The port number on which each of the cache nodes will accept connections. The default port is `6379`."
  type        = number
  default     = 6379
  nullable    = false

  validation {
    condition = alltrue([
      var.port >= 1,
      var.port <= 65535
    ])
    error_message = "Valid values range for `port` from 1 through 65535."
  }
}

variable "ip_address_type" {
  description = "(Optional) The IP versions for cache cluster connections. Valid values are `IPv4`, `IPv6` and `DUALSTACK`. Defaults to `IPv4`"
  type        = string
  default     = "IPv4"
  nullable    = false

  validation {
    condition     = contains(["IPv4", "IPv6", "DUALSTACK"], var.ip_address_type)
    error_message = "Valid values are `IPv4`, `IPv6` and `DUALSTACK`."
  }
}

variable "discovery_ip_address_type" {
  description = "(Optional) The IP version to advertise in the discovery protocol. Valid values are `IPv4` or `IPv6`. Defaults to `IPv4`."
  type        = string
  default     = "IPv4"
  nullable    = false

  validation {
    condition     = contains(["IPv4", "IPv6"], var.discovery_ip_address_type)
    error_message = "Valid values for `discovery_ip_address_type` are `IPv4` or `IPv6`."
  }
}

variable "subnet_group" {
  description = "(Required) The name of the cache subnet group to be used for the ElastiCache Redis cluster."
  type        = string
  nullable    = false
}

variable "preferred_availability_zones" {
  description = "(Optional) A list of AZs(Availability Zones) in which the ElastiCache Redis cluster nodes will be created. The order of the availability zones in the list is considered. The first item in the list will be the primary node. Ignored when updating. Cannot be combined with `cluster_mode.shard_configurations`; use `primary_availability_zone` and `secondary_availability_zones` of each shard instead."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition     = length(var.preferred_availability_zones) == 0 || length(var.cluster_mode.shard_configurations) == 0
    error_message = "`preferred_availability_zones` cannot be combined with `cluster_mode.shard_configurations`."
  }
}

variable "default_security_group" {
  description = <<EOF
  (Optional) The configuration of the default security group for the ElastiCache Redis cluster. `default_security_group` block as defined below.
    (Optional) `enabled` - Whether to use the default security group. Defaults to `true`.
    (Optional) `name` - The name of the default security group. If not provided, the cluster name is used for the name of security group.
    (Optional) `description` - The description of the default security group. Defaults to `Managed by Terraform.`.
    (Optional) `ingress_rules` - A list of ingress rules in a security group. You don't need to specify `protocol`, `from_port`, `to_port`. Just specify source information. Defaults to `[{ id = "default", ipv4_cidrs = ["0.0.0.0/0"] }]`. Each block of `ingress_rules` as defined below.
      (Required) `id` - The ID of the ingress rule. This value is only used internally within Terraform code.
      (Optional) `description` - The description of the rule. Defaults to `Managed by Terraform.`.
      (Optional) `ipv4_cidrs` - The IPv4 network ranges to allow, in CIDR notation.
      (Optional) `ipv6_cidrs` - The IPv6 network ranges to allow, in CIDR notation.
      (Optional) `prefix_lists` - The prefix list IDs to allow.
      (Optional) `security_groups` - The source security group IDs to allow.
      (Optional) `self` - Whether the security group itself will be added as a source to this ingress rule.
  EOF
  type = object({
    enabled     = optional(bool, true)
    name        = optional(string)
    description = optional(string, "Managed by Terraform.")
    ingress_rules = optional(
      list(object({
        id              = string
        description     = optional(string, "Managed by Terraform.")
        ipv4_cidrs      = optional(list(string), [])
        ipv6_cidrs      = optional(list(string), [])
        prefix_lists    = optional(list(string), [])
        security_groups = optional(list(string), [])
        self            = optional(bool, false)
      })),
      [{
        id         = "default"
        ipv4_cidrs = ["0.0.0.0/0"]
      }]
    )
  })
  default  = {}
  nullable = false
}

variable "security_groups" {
  description = "(Optional) A list of security group IDs to assign to the instance."
  type        = list(string)
  default     = []
  nullable    = false
}

variable "default_parameter_group" {
  description = <<EOF
  The configuration for default parameter group of the ElastiCache Redis cluster. Use `parameter_group` if `default_parameter_group.enabled` is `false`. `default_parameter_group` as defined below.

    (Optional) `enabled` - Whether to enable managed parameter group by this module.
    (Optional) `name` - The name of the managed parameter group. If not provided, the name is configured with the cluster name.
    (Optional) `description` - The description of the managed parameter group. Defaults to `Managed by Terraform.`.
    (Optional) `parameters` - The key/value set for Redis parameters of ElastiCache Redis cluster. Each key is the name of the redis parameter. Each value is the value of the redis parameter.
    (Optional) `tags` - A map of tags to add to the parameter group.
  EOF
  type = object({
    enabled     = optional(bool, true)
    name        = optional(string, "")
    description = optional(string, "Managed by Terraform.")
    parameters  = optional(map(string), {})
    tags        = optional(map(string), {})
  })
  default  = {}
  nullable = false
}

variable "parameter_group" {
  description = "(Optional) The name of the parameter group to associate with the ElastiCache Redis cluster. Only required if `default_parameter_group.enabled` is `false`. If this argument is omitted, the default cache parameter group for the specified engine is used. To enable `cluster_mode`, use a parameter group that has the parameter `cluster-enabled` set to `true`."
  type        = string
  default     = null
  nullable    = true
}

variable "password" {
  description = "(Optional) Password used to access a password protected ElastiCache Redis cluster. Can be specified only if `encryption_in_transit.enabled` is `true`."
  type        = string
  default     = ""
  nullable    = false
  sensitive   = true

  validation {
    condition = anytrue([
      length(var.password) == 0,
      length(var.password) >= 16 && length(var.password) <= 128
    ])
    error_message = "`password` must contain from 16 to 128 alphanumeric characters or symbols (excluding @, \", and /)."
  }
  validation {
    condition = (length(var.password) > 0
      ? var.encryption_in_transit.enabled
      : true
    )
    error_message = "When `password` is specified, `encryption_in_transit.enabled` must be `true`."
  }
}

variable "password_wo" {
  description = "(Optional) The write-only password used to access the ElastiCache Redis cluster. Must be between 16 and 128 characters in length. This argument is ephemeral and must be specified together with `password_wo_version`. Can be specified only if `encryption_in_transit.enabled` is `true`. Cannot be specified with `password` or `user_groups`."
  type        = string
  default     = null
  nullable    = true
  sensitive   = true
  ephemeral   = true

  validation {
    condition     = (var.password_wo != null) == (var.password_wo_version != null)
    error_message = "`password_wo` and `password_wo_version` must be supplied together."
  }
  validation {
    condition     = var.password_wo == null ? true : length(var.password_wo) >= 16 && length(var.password_wo) <= 128
    error_message = "`password_wo` must contain from 16 to 128 characters."
  }
}

variable "password_wo_version" {
  description = "(Optional) The version number of the write-only password. Required if `password_wo` is specified. Must be a positive integer known at plan time. Increment this value to update the password."
  type        = number
  default     = null
  nullable    = true

  validation {
    condition     = var.password_wo_version == null ? true : var.password_wo_version > 0 && floor(var.password_wo_version) == var.password_wo_version
    error_message = "`password_wo_version` must be a positive integer."
  }
  validation {
    condition     = var.password_wo_version == null || length(var.password) == 0
    error_message = "`password` cannot be combined with write-only authentication."
  }
  validation {
    condition     = var.password_wo_version == null || var.encryption_in_transit.enabled
    error_message = "Write-only authentication requires `encryption_in_transit.enabled` to be `true`."
  }
  validation {
    condition     = var.password_wo_version == null || length(var.user_groups) == 0
    error_message = "Write-only authentication cannot be combined with `user_groups`."
  }
}

variable "password_update_strategy" {
  description = "(Optional) The strategy to use when updating the password for an existing ElastiCache Redis cluster. Ignored when creating the cluster. Valid values are `SET`, `ROTATE`, and `DELETE`. Defaults to `ROTATE`. If set to `DELETE`, omit `password`, `password_wo`, and `password_wo_version`. If `password_wo` is specified, increment `password_wo_version` when changing from `ROTATE` to `SET`, even if the password is unchanged."
  type        = string
  default     = "ROTATE"
  nullable    = false

  validation {
    condition     = contains(["SET", "ROTATE", "DELETE"], var.password_update_strategy)
    error_message = "Valid values for `password_update_strategy` are `SET`, `ROTATE`, or `DELETE`."
  }
  validation {
    condition     = var.password_update_strategy != "DELETE" || (length(var.password) == 0 && var.password_wo_version == null)
    error_message = "DELETE requires omitting `password`, `password_wo`, and `password_wo_version`."
  }
}

variable "user_groups" {
  description = "(Optional) A set of User Group IDs to associate with the ElastiCache Redis cluster. Only a maximum of one user group ID is valid. The AWS specification allows for multiple IDs, but AWS only allows a maximum size of one."
  type        = set(string)
  default     = []
  nullable    = false
}

variable "encryption_at_rest" {
  description = <<EOF
  (Optional) A configuration for at-rest encryption of the ElastiCache Redis cluster. `encryption_at_rest` as defined below.
    (Optional) `enabled` - Whether to enable at-rest encryption. Defaults to `true`.
    (Optional) `kms_key` - The ARN of the key to use for at-rest encryption. If not supplied, uses service managed encryption key. Can be specified only if `encryption_at_rest.enabled` is `true`.
  EOF
  type = object({
    enabled = optional(bool, true)
    kms_key = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition = var.encryption_at_rest.kms_key == null || try(
      provider::aws::arn_parse(var.encryption_at_rest.kms_key).service == "kms" &&
      can(regex("^(key|alias)/.+$", provider::aws::arn_parse(var.encryption_at_rest.kms_key).resource)),
      false,
    )
    error_message = "When `encryption_at_rest.kms_key` is specified, it must be a valid ARN of the KMS key."
  }
}

variable "encryption_in_transit" {
  description = <<EOF
  (Optional) A configuration for in-transit encryption of the ElastiCache Redis cluster. `encryption_in_transit` as defined below.
    (Optional) `enabled` - Whether to enable in-transit encryption. Defaults to `false`.
    (Optional) `mode` - A setting that enables clients to migrate to in-transit encryption with no downtime. Valid values are `preferred` and `required`. When enabling encryption on an existing replication group, this must first be set to `preferred` before setting it to `required` in a subsequent apply.
  EOF
  type = object({
    enabled = optional(bool, false)
    mode    = optional(string, "preferred")
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["preferred", "required"], var.encryption_in_transit.mode)
    error_message = "Valid values for `mode` are `preferred` or `required`."
  }
}

variable "maintenance" {
  description = <<EOF
  (Optional) A configuration for maintenance of the ElastiCache Redis cluster. `maintenance` as defined below.
    (Optional) `window` - The weekly time range for when maintenance on the ElastiCache Redis cluster is performed. The format is `ddd:hh24:mi-ddd:hh24:mi` (24H Clock UTC). The minimum maintenance window is a 60 minute period. Example: `sun:05:00-sun:09:00`. Defaults to `fri:18:00-fri:20:00`.
    (Optional) `auto_upgrade_minor_version_enabled` - Whether automatically schedule cluster upgrade to the latest minor version, once it becomes available. Cluster upgrade will only be scheduled during the maintenance window. Defaults to `true`.
    (Optional) `notification_sns_topic` - The ARN of an SNS topic to send ElastiCache notifications to.
  EOF
  type = object({
    window                             = optional(string, "fri:18:00-fri:20:00")
    auto_upgrade_minor_version_enabled = optional(bool, true)
    notification_sns_topic             = optional(string)
  })
  default  = {}
  nullable = false
}

variable "backup" {
  description = <<EOF
  (Optional) A configuration for backup of the ElastiCache Redis cluster. `backup` as defined below.
    (Optional) `enabled` - Whether to automatically create a daily backup of a set of replicas. Defaults to `false`.
    (Optional) `window` - The daily time range (in UTC) during which ElastiCache will begin taking a daily snapshot of the ElastiCache Redis cluster. The minimum snapshot window is a 60 minute period. Example: 05:00-09:00. Defaults to `16:00-17:00`.
    (Optional) `retention` - The number of days for which automated backups are retained before they are automatically deleted. Valid value is between `1` and `35`. Defaults to 1.
    (Optional) `final_snapshot_name` - The name of your final node group (shard) snapshot. ElastiCache creates the snapshot from the primary node in the cluster when the replication group is deleted. If omitted, no final snapshot will be made.
  EOF
  type = object({
    enabled             = optional(bool, false)
    window              = optional(string, "16:00-17:00")
    retention           = optional(number, 1)
    final_snapshot_name = optional(string)
  })
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      var.backup.retention >= 1,
      var.backup.retention <= 35,
    ])
    error_message = "The value of `backup.retention` must be between 1 and 35."
  }
}

variable "restore" {
  description = <<EOF
  (Optional) A configuration for source backup of the ElastiCache Redis cluster to restore from. `restore` block as defined below.
    (Optional) `backup_name` - The name of a snapshot from which to restore data into the new node group. Changing the `restore.backup_name` forces a new resource.
    (Optional) `rdb_s3_arns` - A list of ARNs that identify Redis RDB snapshot files stored in Amazon S3. The object names cannot contain any commas.
  EOF
  type = object({
    backup_name = optional(string)
    rdb_s3_arns = optional(list(string), [])
  })
  default  = {}
  nullable = false
}

variable "logging_slow_log" {
  description = <<EOF
  The configuration for streaming Redis Slow Log of the ElastiCache Redis cluster.
    (Optional) `enabled` - Whether to enable streaming Redis Slow Log. Defaults to `false`.
    (Optional) `format` - The format of Redis Slow Log. Valid values are `JSON` or `TEXT`. Defaults to `JSON`.
    (Optional) `destination` - A configuration for streaming Redis Slow Log of the ElastiCache Redis cluster. `destination` block as defined below.
       (Optional) `type` - The destination type for streaming Redis Slow Log. For CloudWatch Logs use `CLOUDWATCH_LOGS` or for Kinesis Data Firehose use `KINESIS_FIREHOSE`. Defaults to `CLOUDWATCH_LOGS`.
       (Optional) `name` - The name of either the CloudWatch Logs LogGroup or Kinesis Data Firehose resource.
  EOF
  type = object({
    enabled = optional(bool, false)
    format  = optional(string, "JSON")
    destination = optional(object({
      type = optional(string, "CLOUDWATCH_LOGS")
      name = optional(string)
    }), {})
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["TEXT", "JSON"], var.logging_slow_log.format)
    error_message = "Valid value for `format` is `TEXT` or `JSON`."
  }
  validation {
    condition     = contains(["CLOUDWATCH_LOGS", "KINESIS_FIREHOSE"], var.logging_slow_log.destination.type)
    error_message = "Valid value for `destination.type` is `CLOUDWATCH_LOGS` or `KINESIS_FIREHOSE`."
  }
  validation {
    condition = anytrue([
      !var.logging_slow_log.enabled,
      var.logging_slow_log.destination.name != null,
    ])
    error_message = "`destination.name` is required if `enabled` is `true`."
  }
}

variable "logging_engine_log" {
  description = <<EOF
  The configuration for streaming Redis Engine Log of the ElastiCache Redis cluster.
    (Optional) `enabled` - Whether to enable streaming Redis Engine Log. Defaults to `false`.
    (Optional) `format` - The format of Redis Engine Log. Valid values are `JSON` or `TEXT`. Defaults to `JSON`.
    (Optional) `destination` - A configuration for streaming Redis Engine Log of the ElastiCache Redis cluster. `destination` block as defined below.
       (Optional) `type` - The destination type for streaming Redis Engine Log. For CloudWatch Logs use `CLOUDWATCH_LOGS` or for Kinesis Data Firehose use `KINESIS_FIREHOSE`. Defaults to `CLOUDWATCH_LOGS`.
       (Optional) `name` - The name of either the CloudWatch Logs LogGroup or Kinesis Data Firehose resource.
  EOF
  type = object({
    enabled = optional(bool, false)
    format  = optional(string, "JSON")
    destination = optional(object({
      type = optional(string, "CLOUDWATCH_LOGS")
      name = optional(string)
    }), {})
  })
  default  = {}
  nullable = false

  validation {
    condition     = contains(["TEXT", "JSON"], var.logging_engine_log.format)
    error_message = "Valid value for `format` is `TEXT` or `JSON`."
  }
  validation {
    condition     = contains(["CLOUDWATCH_LOGS", "KINESIS_FIREHOSE"], var.logging_engine_log.destination.type)
    error_message = "Valid value for `destination.type` is `CLOUDWATCH_LOGS` or `KINESIS_FIREHOSE`."
  }
  validation {
    condition = anytrue([
      !var.logging_engine_log.enabled,
      var.logging_engine_log.destination.name != null,
    ])
    error_message = "`destination.name` is required if `enabled` is `true`."
  }
}

variable "multi_az_enabled" {
  description = "(Optional) Whether to enable Multi-AZ Support for the ElastiCache Redis cluster. If true, `auto_failover_enabled` must also be enabled. Defaults to `false`."
  type        = bool
  default     = false
  nullable    = false

  validation {
    condition = anytrue([
      !var.multi_az_enabled,
      var.multi_az_enabled && var.auto_failover_enabled,
    ])
    error_message = "If Multi-AZ Support is enabled, `auto_failover_enabled` must also be enabled."
  }
}

variable "auto_failover_enabled" {
  description = "(Optional) Whether a read-only replica will be automatically promoted to read/write primary if the existing primary fails. If enabled, `node_size` must be greater than 1. Must be enabled for Redis (cluster mode enabled) cluster. Defaults to `false`. ElastiCache Auto Failover provides enhanced high availability through automatic failover to a read replica in case of a primary node failover."
  type        = bool
  default     = false
  nullable    = false
}

variable "apply_immediately" {
  description = "(Optional) Whether any modifications are applied immediately, or during the next maintenance window. Default to `false`."
  type        = bool
  default     = false
  nullable    = false
}

variable "global_datastore" {
  description = <<EOF
  (Optional) A configuration for Global Datastore of the ElastiCache Redis cluster. `global_datastore` as defined below.
    (Optional) `enabled` - Whether to enable Global Datastore for the ElastiCache Redis cluster. Defaults to `false`.
    (Optional) `name` - The global datastore that is created is named using an autogenerated prefix and the suffix you provide.
    (Optional) `description` - A user-created description for the global replication group.
  EOF
  type = object({
    enabled     = optional(bool, false)
    name        = optional(string)
    description = optional(string, "Managed by Terraform.")
  })
  default  = {}
  nullable = false
}

variable "auto_scaling" {
  description = <<EOF
  (Optional) A configuration for auto scaling of the ElastiCache Redis cluster with Application Auto Scaling. Auto scaling changes the number of shards and replicas outside of Terraform, so changes to `cluster_mode.shard_size` and `cluster_mode.replicas` are ignored after the cluster is created. When a scaling policy is created, ElastiCache scales the cluster into the range of `min_capacity` and `max_capacity`. Auto scaling requires `cluster_mode.state` of `ENABLED` without `cluster_mode.shard_configurations`, Valkey 7.2 or later or Redis OSS 6.0 or later (7.0.7 or later for data tiering node types), and a node type of the `r8g`, `r8gd`, `r7g`, `r7gd`, `r6g`, `r6gd`, `r5`, `m8g`, `m7g`, `m6g`, `m5`, `c8gn` or `c7gn` family in the `large`, `xlarge` or `2xlarge` size. Auto scaling is not supported for clusters in Global Datastore, Outposts or Local Zones. `auto_scaling` as defined below.
    (Optional) `shards` - A configuration for auto scaling of the number of shards. Scaling adds or removes shards like online resharding. `shards` as defined below.
      (Optional) `enabled` - Whether to enable auto scaling of the number of shards. Defaults to `false`.
      (Optional) `min_capacity` - The minimum number of shards. Required if `enabled` is `true`. Valid values are from `1` to `250`.
      (Optional) `max_capacity` - The maximum number of shards. Required if `enabled` is `true`. Must be greater than or equal to `min_capacity`. Valid values are from `1` to `250`.
      (Optional) `suspension` - The configuration to suspend the scaling activities of the number of shards, for example during maintenance or an incident. `suspension` as defined below.
        (Optional) `scale_in` - Whether to suspend the scale-in activities triggered by scaling policies. Defaults to `false`.
        (Optional) `scale_out` - Whether to suspend the scale-out activities triggered by scaling policies. Defaults to `false`.
        (Optional) `scheduled_scaling` - Whether to suspend the scaling activities of scheduled actions. Defaults to `false`.
      (Optional) `target_tracking_policies` - A list of target tracking scaling policies to keep a metric at the target value. Scaling out happens if any of the policies requires it, and scaling in happens only if all of the policies with scale-in enabled allow it. Each item of `target_tracking_policies` as defined below.
        (Required) `name` - The name of the scaling policy. Must be unique in `target_tracking_policies`.
        (Optional) `metric` - The predefined metric to track. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. Each metric can be used in only one policy. Valid values are `PRIMARY_ENGINE_CPU`, `DATABASE_MEMORY` and `DATABASE_CAPACITY`.
          - `PRIMARY_ENGINE_CPU` - The average `EngineCPUUtilization` of the primary nodes (`ElastiCachePrimaryEngineCPUUtilization`).
          - `DATABASE_MEMORY` - The average `DatabaseMemoryUsageCountedForEvictPercentage` (`ElastiCacheDatabaseMemoryUsageCountedForEvictPercentage`). Not supported for data tiering node types.
          - `DATABASE_CAPACITY` - The average `DatabaseCapacityUsageCountedForEvictPercentage`, which includes the SSD usage of data tiering node types (`ElastiCacheDatabaseCapacityUsageCountedForEvictPercentage`). Works best with the `maxmemory-policy` parameter of `noeviction`.
        (Required) `target_value` - The target value of the metric. With `metric`, the value is in percent, and valid values are from `35` to `70`.
        (Optional) `custom_metric` - The CloudWatch metric to track. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. The metric must change in inverse proportion to the number of shards. `custom_metric` as defined below.
          (Required) `namespace` - The namespace of the metric.
          (Required) `name` - The name of the metric.
          (Optional) `dimensions` - A map of the dimensions of the metric. Defaults to `{}`.
          (Optional) `statistic` - The statistic of the metric. Valid values are `Average`, `Minimum`, `Maximum`, `SampleCount` and `Sum`. Defaults to `Average`.
          (Optional) `unit` - The unit of the metric. If provided, must match the unit of the published metric.
        (Optional) `custom_metric_data_queries` - A list of CloudWatch metric data queries to track the result of a metric math expression. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. The final expression must return a single time series that changes in inverse proportion to the number of shards. Each item of `custom_metric_data_queries` as defined below.
          (Required) `id` - A short name of the query, unique in the policy, to refer to the query in `expression`. Must start with a lowercase letter, and contain only letters, numbers and underscores.
          (Optional) `expression` - A math expression on the other queries, such as `m1 / m2`. Exactly one of `expression` or `metric` is required.
          (Optional) `metric` - The CloudWatch metric to query. Exactly one of `expression` or `metric` is required. `metric` as defined below.
            (Required) `namespace` - The namespace of the metric.
            (Required) `name` - The name of the metric.
            (Optional) `dimensions` - A map of the dimensions of the metric. Defaults to `{}`.
            (Required) `statistic` - The statistic of the metric, such as `Average` and `Sum`.
            (Optional) `unit` - The unit of the metric. If provided, must match the unit of the published metric.
          (Optional) `label` - A human-readable label of the query.
          (Optional) `return_data` - Whether the query returns the data of the metric to track. With math expressions, set `true` only for the final expression and `false` for the others. Defaults to `true`.
        (Optional) `scale_in` - The configuration for the scale-in of the policy. `scale_in` as defined below.
          (Optional) `enabled` - Whether the policy can scale in. If `false`, the policy only scales out. Defaults to `true`.
          (Optional) `cooldown_period` - The amount of time, in seconds, after a scale-in activity completes before another scale-in activity can start. If not provided, `900` is used.
        (Optional) `scale_out` - The configuration for the scale-out of the policy. `scale_out` as defined below.
          (Optional) `cooldown_period` - The amount of time, in seconds, after a scale-out activity completes before another scale-out activity can start. If not provided, `600` is used.
      (Optional) `scheduled_actions` - A list of scheduled actions to change `min_capacity` and `max_capacity` at the scheduled time. Terraform reverts the range changed by a scheduled action on the next apply. Each item of `scheduled_actions` as defined below.
        (Required) `name` - The name of the scheduled action. Must be unique in `scheduled_actions`.
        (Required) `schedule` - The schedule of the action. Supports `at(yyyy-mm-ddThh:mm:ss)` for a one-time action, `rate(value unit)` and `cron(fields)` for a recurring action.
        (Optional) `timezone` - The time zone of `at()` and `cron()` expressions in `schedule`, such as `Asia/Seoul`. Cannot be set with `start_time` or `end_time`. If not provided, `UTC` is used.
        (Optional) `start_time` - The date and time to start the recurring schedule, in RFC 3339 format such as `2026-01-01T00:00:00Z`. Cannot be set with `timezone`.
        (Optional) `end_time` - The date and time to end the recurring schedule, in RFC 3339 format such as `2026-01-01T00:00:00Z`. Cannot be set with `timezone`.
        (Optional) `min_capacity` - The minimum number of shards to set at the scheduled time. At least one of `min_capacity` or `max_capacity` is required. Valid values are from `1` to `250`.
        (Optional) `max_capacity` - The maximum number of shards to set at the scheduled time. At least one of `min_capacity` or `max_capacity` is required. Valid values are from `1` to `250`.
    (Optional) `replicas` - A configuration for auto scaling of the number of replicas for each shard. Scaling adds or removes replicas uniformly across all shards. Not supported if the `reserved-memory-percent` parameter is less than `25`. `replicas` as defined below.
      (Optional) `enabled` - Whether to enable auto scaling of the number of replicas. Defaults to `false`.
      (Optional) `min_capacity` - The minimum number of replicas for each shard. Required if `enabled` is `true`. Valid values are from `1` to `5`.
      (Optional) `max_capacity` - The maximum number of replicas for each shard. Required if `enabled` is `true`. Must be greater than or equal to `min_capacity`. Valid values are from `1` to `5`.
      (Optional) `suspension` - The configuration to suspend the scaling activities of the number of replicas. The same as `suspension` of `shards`.
      (Optional) `target_tracking_policies` - A list of target tracking scaling policies to keep a metric at the target value. Scaling out happens if any of the policies requires it, and scaling in happens only if all of the policies with scale-in enabled allow it. Each item of `target_tracking_policies` as defined below.
        (Required) `name` - The name of the scaling policy. Must be unique in `target_tracking_policies`.
        (Optional) `metric` - The predefined metric to track. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. Each metric can be used in only one policy. Valid value is `REPLICA_ENGINE_CPU`.
          - `REPLICA_ENGINE_CPU` - The average `EngineCPUUtilization` of the replica nodes (`ElastiCacheReplicaEngineCPUUtilization`).
        (Required) `target_value` - The target value of the metric. With `metric`, the value is in percent, and valid values are from `35` to `70`.
        (Optional) `custom_metric` - The CloudWatch metric to track. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. The metric must change in inverse proportion to the number of replicas. The same as `custom_metric` of `shards.target_tracking_policies`.
        (Optional) `custom_metric_data_queries` - A list of CloudWatch metric data queries to track the result of a metric math expression. Exactly one of `metric`, `custom_metric` or `custom_metric_data_queries` is required. The final expression must return a single time series that changes in inverse proportion to the number of replicas. Each item is the same as an item of `custom_metric_data_queries` of `shards.target_tracking_policies`.
        (Optional) `scale_in` - The configuration for the scale-in of the policy. `scale_in` as defined below.
          (Optional) `enabled` - Whether the policy can scale in. If `false`, the policy only scales out. Defaults to `true`.
          (Optional) `cooldown_period` - The amount of time, in seconds, after a scale-in activity completes before another scale-in activity can start. If not provided, `900` is used.
        (Optional) `scale_out` - The configuration for the scale-out of the policy. `scale_out` as defined below.
          (Optional) `cooldown_period` - The amount of time, in seconds, after a scale-out activity completes before another scale-out activity can start. If not provided, `600` is used.
      (Optional) `scheduled_actions` - A list of scheduled actions to change `min_capacity` and `max_capacity` at the scheduled time. Terraform reverts the range changed by a scheduled action on the next apply. Each item of `scheduled_actions` as defined below.
        (Required) `name` - The name of the scheduled action. Must be unique in `scheduled_actions`.
        (Required) `schedule` - The schedule of the action. Supports `at(yyyy-mm-ddThh:mm:ss)` for a one-time action, `rate(value unit)` and `cron(fields)` for a recurring action.
        (Optional) `timezone` - The time zone of `at()` and `cron()` expressions in `schedule`, such as `Asia/Seoul`. Cannot be set with `start_time` or `end_time`. If not provided, `UTC` is used.
        (Optional) `start_time` - The date and time to start the recurring schedule, in RFC 3339 format such as `2026-01-01T00:00:00Z`. Cannot be set with `timezone`.
        (Optional) `end_time` - The date and time to end the recurring schedule, in RFC 3339 format such as `2026-01-01T00:00:00Z`. Cannot be set with `timezone`.
        (Optional) `min_capacity` - The minimum number of replicas for each shard to set at the scheduled time. At least one of `min_capacity` or `max_capacity` is required. Valid values are from `1` to `5`.
        (Optional) `max_capacity` - The maximum number of replicas for each shard to set at the scheduled time. At least one of `min_capacity` or `max_capacity` is required. Valid values are from `1` to `5`.
  EOF
  type = object({
    shards = optional(object({
      enabled      = optional(bool, false)
      min_capacity = optional(number)
      max_capacity = optional(number)
      suspension = optional(object({
        scale_in          = optional(bool, false)
        scale_out         = optional(bool, false)
        scheduled_scaling = optional(bool, false)
      }), {})
      target_tracking_policies = optional(list(object({
        name         = string
        metric       = optional(string)
        target_value = number
        custom_metric = optional(object({
          namespace  = string
          name       = string
          dimensions = optional(map(string), {})
          statistic  = optional(string, "Average")
          unit       = optional(string)
        }))
        custom_metric_data_queries = optional(list(object({
          id         = string
          expression = optional(string)
          metric = optional(object({
            namespace  = string
            name       = string
            dimensions = optional(map(string), {})
            statistic  = string
            unit       = optional(string)
          }))
          label       = optional(string)
          return_data = optional(bool, true)
        })))
        scale_in = optional(object({
          enabled         = optional(bool, true)
          cooldown_period = optional(number)
        }), {})
        scale_out = optional(object({
          cooldown_period = optional(number)
        }), {})
      })), [])
      scheduled_actions = optional(list(object({
        name         = string
        schedule     = string
        timezone     = optional(string)
        start_time   = optional(string)
        end_time     = optional(string)
        min_capacity = optional(number)
        max_capacity = optional(number)
      })), [])
    }), {})
    replicas = optional(object({
      enabled      = optional(bool, false)
      min_capacity = optional(number)
      max_capacity = optional(number)
      suspension = optional(object({
        scale_in          = optional(bool, false)
        scale_out         = optional(bool, false)
        scheduled_scaling = optional(bool, false)
      }), {})
      target_tracking_policies = optional(list(object({
        name         = string
        metric       = optional(string)
        target_value = number
        custom_metric = optional(object({
          namespace  = string
          name       = string
          dimensions = optional(map(string), {})
          statistic  = optional(string, "Average")
          unit       = optional(string)
        }))
        custom_metric_data_queries = optional(list(object({
          id         = string
          expression = optional(string)
          metric = optional(object({
            namespace  = string
            name       = string
            dimensions = optional(map(string), {})
            statistic  = string
            unit       = optional(string)
          }))
          label       = optional(string)
          return_data = optional(bool, true)
        })))
        scale_in = optional(object({
          enabled         = optional(bool, true)
          cooldown_period = optional(number)
        }), {})
        scale_out = optional(object({
          cooldown_period = optional(number)
        }), {})
      })), [])
      scheduled_actions = optional(list(object({
        name         = string
        schedule     = string
        timezone     = optional(string)
        start_time   = optional(string)
        end_time     = optional(string)
        min_capacity = optional(number)
        max_capacity = optional(number)
      })), [])
    }), {})
  })
  default  = {}
  nullable = false

  validation {
    condition = alltrue([
      for scaling in [var.auto_scaling.shards, var.auto_scaling.replicas] :
      scaling.min_capacity != null && scaling.max_capacity != null
      if scaling.enabled
    ])
    error_message = "`min_capacity` and `max_capacity` of `auto_scaling.shards` and `auto_scaling.replicas` are required if `enabled` is `true`."
  }
  validation {
    condition = alltrue([
      for capacity in concat(
        [var.auto_scaling.shards.min_capacity, var.auto_scaling.shards.max_capacity],
        var.auto_scaling.shards.scheduled_actions[*].min_capacity,
        var.auto_scaling.shards.scheduled_actions[*].max_capacity,
      ) :
      capacity >= 1 && capacity <= 250
      if capacity != null
    ])
    error_message = "The capacities of `auto_scaling.shards`, including its `scheduled_actions`, must be from `1` to `250`."
  }
  validation {
    condition = alltrue([
      for capacity in concat(
        [var.auto_scaling.replicas.min_capacity, var.auto_scaling.replicas.max_capacity],
        var.auto_scaling.replicas.scheduled_actions[*].min_capacity,
        var.auto_scaling.replicas.scheduled_actions[*].max_capacity,
      ) :
      capacity >= 1 && capacity <= 5
      if capacity != null
    ])
    error_message = "The capacities of `auto_scaling.replicas`, including its `scheduled_actions`, must be from `1` to `5`."
  }
  validation {
    condition = alltrue([
      for policy in concat(var.auto_scaling.shards.target_tracking_policies, var.auto_scaling.replicas.target_tracking_policies) :
      length([
        for metric in [policy.metric, policy.custom_metric, policy.custom_metric_data_queries] :
        metric
        if metric != null
      ]) == 1
    ])
    error_message = "Each of `target_tracking_policies` of `auto_scaling.shards` and `auto_scaling.replicas` requires exactly one of `metric`, `custom_metric` or `custom_metric_data_queries`."
  }
  validation {
    condition = alltrue([
      for policy in var.auto_scaling.shards.target_tracking_policies :
      contains(keys(local.auto_scaling_shard_metrics), policy.metric)
      if policy.metric != null
    ])
    error_message = "Valid values for `metric` of `auto_scaling.shards.target_tracking_policies` are `PRIMARY_ENGINE_CPU`, `DATABASE_MEMORY` and `DATABASE_CAPACITY`."
  }
  validation {
    condition = alltrue([
      for policy in var.auto_scaling.replicas.target_tracking_policies :
      contains(keys(local.auto_scaling_replica_metrics), policy.metric)
      if policy.metric != null
    ])
    error_message = "Valid value for `metric` of `auto_scaling.replicas.target_tracking_policies` is `REPLICA_ENGINE_CPU`."
  }
  validation {
    condition = alltrue([
      for scaling in [var.auto_scaling.shards, var.auto_scaling.replicas] :
      length(compact(scaling.target_tracking_policies[*].metric)) == length(distinct(compact(scaling.target_tracking_policies[*].metric)))
    ])
    error_message = "Each `metric` can be used in only one of `target_tracking_policies` of `auto_scaling.shards` and `auto_scaling.replicas`."
  }
  validation {
    condition = alltrue([
      for policy in concat(var.auto_scaling.shards.target_tracking_policies, var.auto_scaling.replicas.target_tracking_policies) :
      policy.target_value >= 35 && policy.target_value <= 70
      if policy.metric != null
    ])
    error_message = "`target_value` of `target_tracking_policies` with `metric` must be from `35` to `70`."
  }
  validation {
    condition = anytrue([
      !local.is_data_tiering_type,
      !contains(var.auto_scaling.shards.target_tracking_policies[*].metric, "DATABASE_MEMORY"),
    ])
    error_message = "`DATABASE_MEMORY` metric of `auto_scaling.shards.target_tracking_policies` is not supported for data tiering node types. Use `DATABASE_CAPACITY` instead."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.shards.enabled && !var.auto_scaling.replicas.enabled,
      var.cluster_mode.state == "ENABLED",
    ])
    error_message = "Auto scaling requires `cluster_mode.state` to be `ENABLED`."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.shards.enabled && !var.auto_scaling.replicas.enabled,
      length(var.cluster_mode.shard_configurations) == 0,
    ])
    error_message = "Auto scaling cannot be used with `cluster_mode.shard_configurations`. Auto scaling changes the shards, and the AWS provider replaces the cluster to restore the shard configurations."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.shards.enabled && !var.auto_scaling.replicas.enabled,
      !var.global_datastore.enabled,
    ])
    error_message = "Auto scaling is not supported for clusters in Global Datastore."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.shards.enabled && !var.auto_scaling.replicas.enabled,
      try(
        tonumber(split(".", var.engine.version)[0]) * 100 + tonumber(split(".", var.engine.version)[1]) >= local.auto_scaling_min_engine_versions[var.engine.type],
        false,
      ),
    ])
    error_message = "Auto scaling requires Valkey 7.2 or later, or Redis OSS 6.0 or later. Data tiering node types require Redis OSS 7.0.7 or later."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.shards.enabled && !var.auto_scaling.replicas.enabled,
      try(
        contains(local.auto_scaling_node_families, split(".", var.node_instance_type)[1])
        && contains(local.auto_scaling_node_sizes, split(".", var.node_instance_type)[2]),
        false,
      ),
    ])
    error_message = "Auto scaling requires a node type of the `r8g`, `r8gd`, `r7g`, `r7gd`, `r6g`, `r6gd`, `r5`, `m8g`, `m7g`, `m6g`, `m5`, `c8gn` or `c7gn` family in the `large`, `xlarge` or `2xlarge` size."
  }
  validation {
    condition = anytrue([
      !var.auto_scaling.replicas.enabled,
      !var.default_parameter_group.enabled,
      try(tonumber(lookup(var.default_parameter_group.parameters, "reserved-memory-percent", "25")) >= 25, true),
    ])
    error_message = "Auto scaling of replicas requires the `reserved-memory-percent` parameter of `default_parameter_group` to be `25` or greater."
  }
}

variable "timeouts" {
  description = "(Optional) How long to wait for the instance to be created/updated/deleted."
  type = object({
    create = optional(string, "60m")
    update = optional(string, "45m")
    delete = optional(string, "40m")
  })
  default  = {}
  nullable = false
}

variable "tags" {
  description = "(Optional) A map of tags to add to all resources."
  type        = map(string)
  default     = {}
  nullable    = false
}

variable "module_tags_enabled" {
  description = "(Optional) Whether to create AWS Resource Tags for the module information."
  type        = bool
  default     = true
  nullable    = false
}


###################################################
# Resource Group
###################################################

variable "resource_group" {
  description = <<EOF
  (Optional) A configuration of Resource Group for this module. `resource_group` as defined below.
    (Optional) `enabled` - Whether to create Resource Group to find and group AWS resources which are created by this module. Defaults to `true`.
    (Optional) `name` - The name of Resource Group. A Resource Group name can have a maximum of 127 characters, including letters, numbers, hyphens, dots, and underscores. The name cannot start with `AWS` or `aws`. If not provided, a name will be generated using the module name and instance name.
    (Optional) `description` - The description of Resource Group. Defaults to `Managed by Terraform.`.
  EOF
  type = object({
    enabled     = optional(bool, true)
    name        = optional(string, "")
    description = optional(string, "Managed by Terraform.")
  })
  default  = {}
  nullable = false
}
