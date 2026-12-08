#checkov:skip=CKV_GCP_6:MySQL ssl_mode ENCRYPTED_ONLY enforces TLS encryption; Checkov v3.4.11 does not recognise this valid MySQL mode.
resource "google_sql_database_instance" "mysql" {
  project             = var.project_id
  name                = "mysql-${var.environment}"
  region              = var.region
  database_version    = "MYSQL_8_4"
  deletion_protection = var.deletion_protection

  settings {
    tier              = var.mysql_tier
    edition           = "ENTERPRISE"
    availability_type = "REGIONAL"
    disk_type         = "PD_SSD"
    disk_size         = 20
    disk_autoresize   = true

    backup_configuration {
      enabled         = true
      binary_log_enabled = true
    }

    ip_configuration {
      ipv4_enabled    = false
      private_network = var.network_id
      ssl_mode         = "ENCRYPTED_ONLY"
    }
  }
}

resource "google_sql_database" "app" {
  project  = var.project_id
  name     = "app-${var.environment}"
  instance = google_sql_database_instance.mysql.name
}

