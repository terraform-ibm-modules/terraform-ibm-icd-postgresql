##############################################################################
# Input Variables
##############################################################################

variable "resource_group_id" {
  type        = string
  description = "The resource group ID where the PostgreSQL instance will be created."
}

variable "name" {
  type        = string
  description = "The name to give the Postgresql instance."
}

variable "postgresql_version" {
  type        = string
  description = "Version of the PostgreSQL instance. If no value is passed, the current preferred version of IBM Cloud Databases is used."
  default     = null
}

variable "region" {
  type        = string
  description = "The region where you want to deploy your instance."
  default     = "us-south"
}

variable "plan" {
  type        = string
  description = "The name of the service plan that you choose for your PostgreSQL instance"
  default     = "standard"

  validation {
    condition = anytrue([
      var.plan == "standard",
      var.plan == "standard-gen2",
    ])
    error_message = "Only supported plans are standard and standard-gen2"
  }
}

variable "remote_leader_crn" {
  type        = string
  description = "A CRN of the leader database to make the replica(read-only) deployment. The leader database is created by a database deployment with the same service ID. A read-only replica is set up to replicate all of your data from the leader deployment to the replica deployment by using asynchronous replication. For more information, see https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-read-only-replicas"
  default     = null

  # Gen2 remote_leader_crn is not supported yet
  validation {
    condition     = local.is_classic || (local.is_gen2 && var.remote_leader_crn == null)
    error_message = "`remote_leader_crn` is only supported for classic instances, remove `remote_leader_crn` or select a classic `plan`."
  }

}

##############################################################################
# ICD hosting model properties
##############################################################################

variable "members" {
  type        = number
  description = "Allocated number of members. Members can be scaled up but not down."
  default     = 2
  # Validation is done in the Terraform plan phase by the IBM provider, so no need to add extra validation here.
}

variable "member_zones" {
  type        = list(string)
  description = "The availability zone of the single member, for example `[\"eu-de-1\"]`. Only supported when `members` is 1 and must contain exactly one zone. Cannot be changed after provisioning. [Learn more](https://cloud.ibm.com/docs/cloud-databases-gen2?topic=cloud-databases-gen2-single-node)."
  default     = null

  validation {
    condition     = var.member_zones == null ? true : (local.is_gen2 && var.members == 1 && length(var.member_zones) == 1)
    error_message = "`member_zones` is only supported for Gen2 instances with `members` set to 1 and exactly one zone, remove `member_zones`, or select a Gen2 `plan`, set `members` to 1 and specify exactly one zone."
  }
}

variable "cpu_count" {
  type        = number
  description = "Allocated dedicated CPU per member. For shared CPU, set to 0. [Learn more](https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-resources-scaling)"
  default     = 0
  # Validation is done in the Terraform plan phase by the IBM provider, so no need to add extra validation here.
}

variable "disk_mb" {
  type        = number
  description = "Allocated disk per member. [Learn more](https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-resources-scaling)"
  # Retain classic minimum default to avoid impacting existing consumers
  default = 5120
  # Gen2 minimum is 10240, although the provider will just say 10.
  validation {
    condition     = local.is_classic || (local.is_gen2 && var.disk_mb >= 10240)
    error_message = "`disk_mb` for Gen2 must be 10240 or more, either set the `disk_mb` input or select a classic `plan`."
  }

  validation {
    condition     = local.is_gen2 || (local.is_classic && var.disk_mb >= 5120)
    error_message = "`disk_mb` for Classic must be 5120 or more, set the `disk_mb`."
  }
}

variable "member_host_flavor" {
  type        = string
  description = "Allocated host flavor per member. [Learn more](https://registry.terraform.io/providers/IBM-Cloud/ibm/latest/docs/resources/database#host_flavor)."
  default     = null
  # Validation is done in the Terraform plan phase by the IBM provider, so no need to add extra validation here.
}

variable "memory_mb" {
  type        = number
  description = "Allocated memory per member. [Learn more](https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-resources-scaling)"
  default     = 4096
  # Validation is done in the Terraform plan phase by the IBM provider, so no need to add extra validation here.
}

variable "admin_pass" {
  type        = string
  description = "The password for the database administrator. If the admin password is null then the admin user ID cannot be accessed. More users can be specified in a user block."
  default     = null
  sensitive   = true

  validation {
    condition     = local.is_classic || (local.is_gen2 && var.admin_pass == null)
    error_message = "`admin_pass` is only supported for classic instances, remove `admin_pass` or select a classic `plan`."
  }
}

variable "users" {
  type = list(object({
    name     = string
    password = string # pragma: allowlist secret
    type     = optional(string)
    role     = optional(string)
  }))
  description = "A list of users that you want to create on the database. Multiple blocks are allowed. The user password must be in the range of 10-32 characters. Be warned that in most case using IAM service credentials (via the var.service_credential_names) is sufficient to control access to the Postgres instance. This blocks creates native postgres database users, more info on that can be found here https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-user-management&interface=ui"
  default     = []
  sensitive   = true

  validation {
    condition     = local.is_classic || (local.is_gen2 && length(var.users) == 0)
    error_message = "`users` is only supported for classic instances, remove `users` or select a classic `plan`."
  }
}

variable "service_credential_names" {
  type = list(object({
    name     = string
    role     = optional(string, "Viewer")
    endpoint = optional(string, "private")
  }))
  description = "List of service credentials to create for the database, including name and optionally role and endpoint type."
  default     = []

  validation {
    condition     = local.is_classic || (local.is_gen2 && alltrue([for credential in var.service_credential_names : contains(["Manager", "Writer"], credential.role)]))
    error_message = "`service_credential_names` role must be one of the following: `Manager` or `Writer` for Gen2 instances."
  }

  validation {
    condition     = local.is_gen2 || (local.is_classic && alltrue([for credential in var.service_credential_names : contains(["Administrator", "Operator", "Viewer", "Editor"], credential.role)]))
    error_message = "`service_credential_names` role must be one of the following: `Administrator`, `Operator`, `Viewer` or `Editor` for classic instances."
  }

  validation {
    condition     = alltrue([for credential in var.service_credential_names : contains(["public", "private"], credential.endpoint)])
    error_message = "`service_credential_names` endpoint must be `public` or `private`."
  }

  validation {
    condition = !(
      var.service_endpoints == "private" &&
      anytrue([for credential in var.service_credential_names : credential.endpoint == "public"])
    )
    error_message = "When `service_endpoints` is set to `private`, `service_credential_names.endpoint` value cannot be `public`."
  }

  validation {
    condition = !(
      var.service_endpoints == "public" &&
      anytrue([for credential in var.service_credential_names : credential.endpoint == "private"])
    )
    error_message = "When `service_endpoints` is set to `public`, `service_credential_names.endpoint` value cannot be `private`."
  }
}

variable "service_endpoints" {
  type        = string
  description = "Specify whether you want to enable the public, private, or both service endpoints. Supported values are 'public', 'private', or 'public-and-private'."
  default     = "private"

  validation {
    condition     = contains(["public", "private", "public-and-private"], var.service_endpoints)
    error_message = "Valid values for service_endpoints are 'public', 'public-and-private', and 'private'"
  }
}

variable "resource_tags" {
  type        = list(string)
  description = "Add user resource tags to the PostgreSQL instance to organize, track, and manage costs. [Learn more](https://cloud.ibm.com/docs/account?topic=account-tag&interface=ui#tag-types)."
  default     = []
  validation {
    condition     = alltrue([for tag in var.resource_tags : can(regex("^[A-Za-z0-9 _\\-.:]{1,128}$", tag))])
    error_message = "Each resource tag must be 128 characters or less and may contain only A-Z, a-z, 0-9, spaces, underscore (_), hyphen (-), period (.), and colon (:)."
  }
}

variable "access_tags" {
  type        = list(string)
  description = "Add access management tags to the PostgreSQL instance to control access. [Learn more](https://cloud.ibm.com/docs/account?topic=account-tag&interface=ui#create-access-console)."
  default     = []

  validation {
    condition = alltrue([
      for tag in var.access_tags : can(regex("[\\w\\-_\\.]+:[\\w\\-_\\.]+", tag)) && length(tag) <= 128
    ])
    error_message = "Tags must match the regular expression \"[\\w\\-_\\.]+:[\\w\\-_\\.]+\", see https://cloud.ibm.com/docs/account?topic=account-tag&interface=ui#limits for more details"
  }
}

variable "version_upgrade_skip_backup" {
  type        = bool
  description = "Whether to skip taking a backup before upgrading the database version. Attention: Skipping a backup is not recommended. Skipping a backup before a version upgrade is dangerous and may result in data loss if the upgrade fails at any stage — there will be no immediate backup to restore from."
  default     = false
}

variable "deletion_protection" {
  type        = bool
  description = "Enable deletion protection within terraform. This is not a property of the resource and does not prevent deletion outside of terraform. The database can not be deleted by terraform when this value is set to 'true'. In order to delete with terraform the value must be set to 'false' and a terraform apply performed before the destroy is performed. The default is 'true'."
  default     = true
}

variable "update_timeout" {
  type        = string
  description = "A database update may require a longer timeout for the update to complete. The default is 120 minutes. Set this variable to change the `update` value in the `timeouts` block. [Learn more](https://developer.hashicorp.com/terraform/language/resources/syntax#operation-timeouts)."
  default     = "120m"
}

variable "create_timeout" {
  type        = string
  description = "A database creation may require a longer timeout for the creation to complete. The default is 120 minutes. Set this variable to change the `create` value in the `timeouts` block. [Learn more](https://developer.hashicorp.com/terraform/language/resources/syntax#operation-timeouts)."
  default     = "120m"
}

variable "delete_timeout" {
  type        = string
  description = "A database deletion may require a longer timeout for the deletion to complete. The default is 15 minutes. Set this variable to change the `delete` value in the `timeouts` block. [Learn more](https://developer.hashicorp.com/terraform/language/resources/syntax#operation-timeouts)."
  default     = "15m"
}

variable "configuration" {
  type = object({
    # Supported by both classic (gen1) and gen2 plans (valid values differ per generation, see validations)
    shared_buffers             = optional(number)
    max_connections            = optional(number)
    max_prepared_transactions  = optional(number)
    wal_level                  = optional(string)
    max_wal_senders            = optional(number)
    max_replication_slots      = optional(number)
    log_min_duration_statement = optional(number)
    log_connections            = optional(any) # classic: string (`on`/`off`), gen2: bool
    log_disconnections         = optional(any) # classic: string (`on`/`off`), gen2: bool

    # Classic (gen1) plans only
    synchronous_commit       = optional(string)
    effective_io_concurrency = optional(number)
    deadlock_timeout         = optional(number)
    tcp_keepalives_idle      = optional(number)
    tcp_keepalives_interval  = optional(number)
    tcp_keepalives_count     = optional(number)
    archive_timeout          = optional(number)

    # Gen2 plans only
    max_locks_per_transaction       = optional(number)
    max_worker_processes            = optional(number)
    max_logical_replication_workers = optional(number)
    pgaudit_log                     = optional(string)
    pgaudit_role                    = optional(string)
  })
  description = "Database configuration parameters. Supported parameters and values differ between classic (gen1) and gen2 plans. For classic, see https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-changing-configuration&interface=api. For gen2, see https://cloud.ibm.com/docs/databases-for-postgresql-gen2?topic=databases-for-postgresql-gen2-configure-parameters&interface=cli. Classic only: `synchronous_commit`, `effective_io_concurrency`, `deadlock_timeout`, `tcp_keepalives_idle`, `tcp_keepalives_interval`, `tcp_keepalives_count`, `archive_timeout`. Gen2 only: `max_locks_per_transaction`, `max_worker_processes`, `max_logical_replication_workers`, `pgaudit_log`, `pgaudit_role`. `log_connections` and `log_disconnections` are strings (`on`/`off`) for classic and booleans for gen2."
  default     = null

  ##############################################################
  # Parameters restricted to a single generation
  ##############################################################

  validation {
    condition     = var.configuration == null ? true : (local.is_classic ? true : alltrue([for k in ["synchronous_commit", "effective_io_concurrency", "deadlock_timeout", "tcp_keepalives_idle", "tcp_keepalives_interval", "tcp_keepalives_count", "archive_timeout"] : var.configuration[k] == null]))
    error_message = "The `configuration` parameters `synchronous_commit`, `effective_io_concurrency`, `deadlock_timeout`, `tcp_keepalives_idle`, `tcp_keepalives_interval`, `tcp_keepalives_count` and `archive_timeout` are only supported for classic instances."
  }

  validation {
    condition     = var.configuration == null ? true : (local.is_gen2 ? true : alltrue([for k in ["max_locks_per_transaction", "max_worker_processes", "max_logical_replication_workers", "pgaudit_log", "pgaudit_role"] : var.configuration[k] == null]))
    error_message = "The `configuration` parameters `max_locks_per_transaction`, `max_worker_processes`, `max_logical_replication_workers`, `pgaudit_log` and `pgaudit_role` are only supported for gen2 instances. For classic, `max_locks_per_transaction` is not yet supported due to a provider issue: https://github.com/IBM-Cloud/terraform-provider-ibm/issues/5403."
  }

  ##############################################################
  # Parameters supported by both generations, with generation specific values
  ##############################################################

  validation {
    condition     = var.configuration == null ? true : (var.configuration.log_connections == null ? true : (local.is_gen2 ? (var.configuration.log_connections == true || var.configuration.log_connections == false) : (var.configuration.log_connections == "on" || var.configuration.log_connections == "off")))
    error_message = "Value for `configuration[\"log_connections\"]` must be a boolean for gen2 instances, or either `on` or `off` for classic instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.log_disconnections == null ? true : (local.is_gen2 ? (var.configuration.log_disconnections == true || var.configuration.log_disconnections == false) : (var.configuration.log_disconnections == "on" || var.configuration.log_disconnections == "off")))
    error_message = "Value for `configuration[\"log_disconnections\"]` must be a boolean for gen2 instances, or either `on` or `off` for classic instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_connections == null ? true : (local.is_gen2 ? (var.configuration.max_connections >= 25 && var.configuration.max_connections <= 500) : true))
    error_message = "Value for `configuration[\"max_connections\"]` must be between 25 and 500 for gen2 instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_prepared_transactions == null ? true : (local.is_gen2 ? (var.configuration.max_prepared_transactions >= 0 && var.configuration.max_prepared_transactions <= 500) : true))
    error_message = "Value for `configuration[\"max_prepared_transactions\"]` must be between 0 and 500 for gen2 instances, if specified."
  }

  # wal_level validation is only applied to gen2. Skipped for classic due to issue #508 and #512
  validation {
    condition     = var.configuration == null ? true : (var.configuration.wal_level == null ? true : (local.is_gen2 ? contains(["replica", "logical"], var.configuration.wal_level) : true))
    error_message = "Value for `configuration[\"wal_level\"]` must be either `replica` or `logical` for gen2 instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_wal_senders == null ? true : (local.is_gen2 ? (var.configuration.max_wal_senders >= 10 && var.configuration.max_wal_senders <= 40) : var.configuration.max_wal_senders >= 12))
    error_message = "Value for `configuration[\"max_wal_senders\"]` must be between 10 and 40 for gen2 instances, or 12 or more for classic instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_replication_slots == null ? true : (local.is_gen2 ? (var.configuration.max_replication_slots >= 10 && var.configuration.max_replication_slots <= 40) : var.configuration.max_replication_slots >= 10))
    error_message = "Value for `configuration[\"max_replication_slots\"]` must be between 10 and 40 for gen2 instances, or 10 or more for classic instances, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.log_min_duration_statement == null ? true : (local.is_gen2 ? (var.configuration.log_min_duration_statement >= -1 && var.configuration.log_min_duration_statement <= 3600000) : var.configuration.log_min_duration_statement >= 100))
    error_message = "Value for `configuration[\"log_min_duration_statement\"]` must be between -1 and 3600000 for gen2 instances, or 100 or more for classic instances, if specified."
  }

  ##############################################################
  # Classic only parameters
  ##############################################################

  validation {
    condition     = var.configuration == null ? true : (var.configuration.synchronous_commit == null ? true : contains(["local", "on", "off"], var.configuration.synchronous_commit))
    error_message = "Value for `configuration[\"synchronous_commit\"]` must be one of `local`, `on`, or `off`, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.deadlock_timeout == null ? true : var.configuration.deadlock_timeout >= 100)
    error_message = "Value for `configuration[\"deadlock_timeout\"]` must be 100 or more, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.archive_timeout == null ? true : var.configuration.archive_timeout >= 300)
    error_message = "Value for `configuration[\"archive_timeout\"]` must be 300 or more, if specified."
  }

  ##############################################################
  # Gen2 only parameters
  ##############################################################

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_locks_per_transaction == null ? true : (var.configuration.max_locks_per_transaction >= 10 && var.configuration.max_locks_per_transaction <= 1024))
    error_message = "Value for `configuration[\"max_locks_per_transaction\"]` must be between 10 and 1024, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_worker_processes == null ? true : var.configuration.max_worker_processes >= 8)
    error_message = "Value for `configuration[\"max_worker_processes\"]` must be 8 or more, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_logical_replication_workers == null ? true : var.configuration.max_logical_replication_workers >= 4)
    error_message = "Value for `configuration[\"max_logical_replication_workers\"]` must be 4 or more, if specified."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_worker_processes != null && var.configuration.max_logical_replication_workers != null ? var.configuration.max_worker_processes >= var.configuration.max_logical_replication_workers + 4 : true)
    error_message = "Value for `configuration[\"max_worker_processes\"]` must be greater than or equal to `configuration[\"max_logical_replication_workers\"]` + 4, if both are specified. [Learn more](https://cloud.ibm.com/docs/databases-for-postgresql-gen2?topic=databases-for-postgresql-gen2-configure-parameters#max_worker_processes)."
  }

  validation {
    condition     = var.configuration == null ? true : (var.configuration.max_wal_senders != null && var.configuration.max_replication_slots != null && local.is_gen2 ? var.configuration.max_wal_senders >= var.configuration.max_replication_slots : true)
    error_message = "Value for `configuration[\"max_wal_senders\"]` must be greater than or equal to `configuration[\"max_replication_slots\"]` for gen2 instances, if both are specified. [Learn more](https://cloud.ibm.com/docs/databases-for-postgresql-gen2?topic=databases-for-postgresql-gen2-configure-parameters&interface=cli#changing-configuration-max-replication-slots)."
  }
}

##############################################################
# Auto Scaling
##############################################################

variable "auto_scaling" {
  type = object({
    disk = object({
      capacity_enabled             = optional(bool, false)
      free_space_less_than_percent = optional(number, 10)
      io_above_percent             = optional(number, 90)
      io_enabled                   = optional(bool, false)
      io_over_period               = optional(string, "15m")
      rate_increase_percent        = optional(number, 10)
      rate_limit_mb_per_member     = optional(number, 3670016)
      rate_period_seconds          = optional(number, 900)
      rate_units                   = optional(string, "mb")
    })
    memory = object({
      io_above_percent         = optional(number, 90)
      io_enabled               = optional(bool, false)
      io_over_period           = optional(string, "15m")
      rate_increase_percent    = optional(number, 10)
      rate_limit_mb_per_member = optional(number, 114688)
      rate_period_seconds      = optional(number, 900)
      rate_units               = optional(string, "mb")
    })
  })
  description = "Optional rules to allow the database to increase resources in response to usage. Only a single autoscaling block is allowed. Make sure you understand the effects of autoscaling, especially for production environments. See https://ibm.biz/autoscaling-considerations in the IBM Cloud Docs."
  default     = null

  validation {
    condition     = local.is_classic || (local.is_gen2 && var.auto_scaling == null)
    error_message = "`auto_scaling` is only supported for classic instances, remove `auto_scaling` or select a classic `plan`."
  }
}

##############################################################
# Encryption
##############################################################

variable "use_ibm_owned_encryption_key" {
  type        = bool
  description = "IBM Cloud Databases will secure your deployment's data at rest automatically with an encryption key that IBM hold. Alternatively, you may select your own Key Management System instance and encryption key (Key Protect) by setting this to false. If setting to false, a value must be passed for the `kms_key_crn` input."
  default     = true

  validation {
    condition = !(
      var.use_ibm_owned_encryption_key == true &&
      (var.kms_key_crn != null || var.backup_encryption_key_crn != null)
    )
    error_message = "When 'use_ibm_owned_encryption_key' is true, 'kms_key_crn' and 'backup_encryption_key_crn' must both be null."
  }

  validation {
    condition     = var.use_ibm_owned_encryption_key || var.kms_key_crn != null
    error_message = "When setting 'use_ibm_owned_encryption_key' to false, a value must be passed for 'kms_key_crn'."
  }

  validation {
    condition = (
      var.use_ibm_owned_encryption_key ||
      var.backup_encryption_key_crn == null ||
      (!var.use_default_backup_encryption_key && !var.use_same_kms_key_for_backups)
    )
    error_message = "When passing a value for 'backup_encryption_key_crn' you cannot set 'use_default_backup_encryption_key' to true or 'use_ibm_owned_encryption_key' to false."
  }

  validation {
    condition = (
      local.is_gen2 ||
      local.is_classic && (
        var.use_ibm_owned_encryption_key ||
        var.backup_encryption_key_crn != null ||
        var.use_same_kms_key_for_backups
      )
    )
    error_message = "When 'use_same_kms_key_for_backups' is set to false, a value needs to be passed for 'backup_encryption_key_crn'."
  }
}

variable "use_default_backup_encryption_key" {
  type        = bool
  description = "When `use_ibm_owned_encryption_key` is set to false, backups will be encrypted with either the key specified in `kms_key_crn`, or in `backup_encryption_key_crn` if a value is passed. If you do not want to use your own key for backups encryption, you can set this to `true` to use the IBM Cloud Databases default encryption for backups. Alternatively set `use_ibm_owned_encryption_key` to true to use the default encryption for both backups and deployment data."
  default     = false
}

variable "kms_key_crn" {
  type        = string
  description = "The CRN of a Key Protect encryption key to encrypt your data. Applies only if `use_ibm_owned_encryption_key` is false. By default this key is used for both deployment data and backups, but this behaviour can be altered using the `use_same_kms_key_for_backups` and `backup_encryption_key_crn` inputs. Bare in mind that backups encryption is only available in certain regions. See [Bring your own key for backups](https://cloud.ibm.com/docs/cloud-databases?topic=cloud-databases-key-protect&interface=ui#key-byok)."
  default     = null

  validation {
    condition = anytrue([
      var.kms_key_crn == null,
      can(regex(".*kms.*", var.kms_key_crn)),
      can(regex(".*hs-crypto.*", var.kms_key_crn)),
    ])
    error_message = "Value must be the KMS key CRN from a Key Protect instance."
  }
}

variable "use_same_kms_key_for_backups" {
  type        = bool
  description = "Set this to false if you wan't to use a different key that you own to encrypt backups. When set to false, a value is required for the `backup_encryption_key_crn` input. Alternatively set `use_default_backup_encryption_key` to true to use the IBM Cloud Databases default encryption. Applies only if `use_ibm_owned_encryption_key` is false. Bare in mind that backups encryption is only available in certain regions. See [Bring your own key for backups](https://cloud.ibm.com/docs/cloud-databases?topic=cloud-databases-key-protect&interface=ui#key-byok)."
  default     = true
}

variable "backup_encryption_key_crn" {
  type        = string
  description = "The CRN of a Key Protect encryption key that you want to use for encrypting the disk that holds deployment backups. Applies only if `use_ibm_owned_encryption_key` is false and `use_same_kms_key_for_backups` is false. If no value is passed, and `use_same_kms_key_for_backups` is true, the value of `kms_key_crn` is used. Alternatively set `use_default_backup_encryption_key` to true to use the IBM Cloud Databases default encryption. Bare in mind that backups encryption is only available in certain regions. See [Bring your own key for backups](https://cloud.ibm.com/docs/cloud-databases?topic=cloud-databases-key-protect&interface=ui#key-byok)."
  default     = null

  validation {
    condition = anytrue([
      var.backup_encryption_key_crn == null,
      can(regex(".*kms.*", var.backup_encryption_key_crn)),
      can(regex(".*hs-crypto.*", var.backup_encryption_key_crn)),
    ])
    error_message = "Value must be the KMS key CRN from a Key Protect instance in one of the supported backup regions."
  }

  validation {
    condition     = local.is_classic || (local.is_gen2 && var.backup_encryption_key_crn == null)
    error_message = "`backup_encryption_key_crn` is only supported for classic instances, remove `backup_encryption_key_crn` or select a classic `plan`."
  }
}

variable "skip_iam_authorization_policy" {
  type        = bool
  description = "Set to true to skip the creation of IAM authorization policies. When set to false (default), a policy that permits all Databases for PostgreSQL instances in the given resource group 'Reader' access to the Key Protect encryption key provided in the `kms_key_crn` and `backup_encryption_key_crn` inputs (required for KMS encryption) will be created. Skip only if one already exists in your account; no policy is created if `use_ibm_owned_encryption_key` is true."
  default     = false
}

variable "skip_independent_backup_auth_policies" {
  type        = bool
  description = "Set to true to skip the creation of independent backup authorization policies. When set to false (default). The following 2 policies will be created - (1) a policy that permits Databases for PostgreSQL instances in the given resource group 'Editor' access to the independent backups service (`gen2_independent_backups_policy`), (2) a policy that permits Databases for PostgreSQL instances in the given resource group 'Viewer' access to the resource group (`gen2_resource_group_policy`)."
  default     = false
}

##############################################################
# Context-based restriction (CBR)
##############################################################

variable "cbr_rules" {
  type = list(object({
    description = string
    account_id  = string
    rule_contexts = list(object({
      attributes = optional(list(object({
        name  = string
        value = string
    }))) }))
    enforcement_mode = string
    tags = optional(list(object({
      name  = string
      value = string
    })))
  }))
  description = "The context-based restrictions rule to create. Only one rule is allowed."
  default     = []
  # Validation happens in the rule module
  validation {
    condition     = length(var.cbr_rules) <= 1
    error_message = "Only one CBR rule is allowed."
  }
}

variable "async_restore" {
  type        = bool
  description = "Set it to `true`, to initiate the restore as an asynchronous operation, which helps to reduce end-to-end restore time. This feature can only be used when the source and target PostgreSQL databases are running the same major version."
  default     = false
}

##############################################################
# Backup
##############################################################

variable "backup_crn" {
  type        = string
  description = "The CRN of a backup resource to restore from. The backup is created by a database deployment with the same service ID. The backup is loaded after provisioning and the new deployment starts up that uses that data. Supports classic backup CRNs in the format crn:v1:<…>:backup: and Gen2 independent backup CRNs in the format crn:v1:<…>:databases-independent-backups:<…>. If omitted, the database is provisioned empty."
  default     = null

  validation {
    condition = anytrue([
      var.backup_crn == null,
      can(regex("^crn:.*:backup:", var.backup_crn)),
      can(regex("^crn:.*:databases-independent-backups:", var.backup_crn))
    ])
    error_message = "backup_crn must be null, OR a classic backup CRN containing ':backup:', OR a Gen2 independent backup CRN containing ':databases-independent-backups:'"
  }

  validation {
    condition = anytrue([
      var.backup_crn == null,
      !can(regex("^crn:.*:databases-independent-backups:", var.backup_crn)),
      can(regex("-gen2$", var.plan))
    ])
    error_message = "A Gen2 independent backup CRN (containing ':databases-independent-backups:') can only be used with a Gen2 plan (plan must end with '-gen2')."
  }

  validation {
    condition = anytrue([
      var.backup_crn == null,
      !can(regex("^crn:.*:backup:", var.backup_crn)),
      !can(regex("-gen2$", var.plan))
    ])
    error_message = "A classic backup CRN (containing ':backup:') cannot be used with a Gen2 plan."
  }
}

##############################################################
# Point-In-Time Recovery (PITR)
##############################################################

variable "pitr_id" {
  type        = string
  description = "(Optional) The ID of the source deployment PostgreSQL instance that you want to recover back to. The PostgreSQL instance is expected to be in an up and in running state."
  default     = null

  validation {
    condition     = var.pitr_id != null ? true : var.pitr_time == null
    error_message = "To use Point-In-Time Recovery (PITR), a value for var.pitr_id needs to be set when var.pitr_time is specified. Otherwise, unset var.pitr_time."
  }

  validation {
    condition     = var.pitr_id == null ? true : var.pitr_time != null
    error_message = "To use Point-In-Time Recovery (PITR), a value for var.pitr_time needs to be set when var.pitr_id is specified. Otherwise, unset var.pitr_id."
  }

  validation {
    condition     = local.is_classic || (local.is_gen2 && var.pitr_id == null)
    error_message = "`pitr_id` is only supported for classic instances, either remove `pitr_id` or select a classic `plan`."
  }
}

variable "pitr_time" {
  type        = string
  description = "(Optional) The timestamp in UTC format (%Y-%m-%dT%H:%M:%SZ) for any time in the last 7 days that you want to restore to. If empty string (\"\") is passed, earliest_point_in_time_recovery_time will be used as pitr_time. To retrieve the timestamp, run the command (ibmcloud cdb postgresql earliest-pitr-timestamp <deployment name or CRN>). For more info on Point-in-time Recovery, see https://cloud.ibm.com/docs/databases-for-postgresql?topic=databases-for-postgresql-pitr"
  default     = null

  validation {
    condition     = local.is_classic || (local.is_gen2 && var.pitr_time == null)
    error_message = "`pitr_time` is only supported for classic instances, remove `pitr_time` or select a classic `plan`."
  }
}
