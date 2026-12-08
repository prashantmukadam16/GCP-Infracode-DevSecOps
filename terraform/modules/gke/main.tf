resource "google_compute_subnetwork" "gke" {
  project                  = var.project_id
  name                     = "gke-${var.environment}"
  region                   = var.region
  network                  = var.network_id
  ip_cidr_range            = var.subnet_cidr
  private_ip_google_access = true

  secondary_ip_range {
      range_name    = "gke-pods-${var.environment}"
      ip_cidr_range = var.pods_cidr
    }

  secondary_ip_range {
      range_name    = "gke-services-${var.environment}"
      ip_cidr_range = var.services_cidr
  }

  # VPC Flow Logs
  log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

#checkov:skip=CKV_GCP_12:Autopilot uses GKE Dataplane V2 with managed Kubernetes network policy.
#checkov:skip=CKV_GCP_61:Autopilot enables intranode visibility by default; VPC Flow Logs are enabled on the GKE subnet.
#checkov:skip=CKV_GCP_69:Autopilot enables the GKE Metadata Server by default; Workload Identity is configured.
#checkov:skip=CKV_GCP_65:No Google Workspace or Cloud Identity security group is currently available. GKE access is managed through approved individual IAM identities as a documented interim control.
#checkov:skip=CKV_GCP_66:Binary Authorization enforcement is intentionally deferred until image signing, trusted attestations and admission policies are implemented and tested. Current policy remains ALWAYS_ALLOW.
resource "google_container_cluster" "gke" {
  project          = var.project_id
  name             = "gke-${var.environment}"
  location         = var.region
  enable_autopilot = true
  network          = var.network_id
  subnetwork       = google_compute_subnetwork.gke.id
  networking_mode  = "VPC_NATIVE"

  # Cluster resource labels
  resource_labels = {
    application = "gcp-ai-3tier"
    environment = var.environment
    managed_by  = "terraform"
  }

  # Disable client certificate authentication
  master_auth {
    client_certificate_config {
      issue_client_certificate = false
    }
  }

  private_cluster_config {
    enable_private_nodes    = true
    enable_private_endpoint = true
    master_ipv4_cidr_block  = "172.16.0.0/28"
  }

  ip_allocation_policy {
    cluster_secondary_range_name  = "gke-pods-${var.environment}"
    services_secondary_range_name = "gke-services-${var.environment}"
  }

  workload_identity_config {
    workload_pool = "${var.project_id}.svc.id.goog"
  }

  release_channel {
    channel = "REGULAR"
  }

  deletion_protection = var.deletion_protection

  depends_on = [google_compute_subnetwork.gke]

  master_authorized_networks_config {
  gcp_public_cidrs_access_enabled = false

  cidr_blocks {
    cidr_block   = var.master_authorized_cidr
    display_name = "Jenkins-Server"
    }
  } 
}
