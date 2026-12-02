resource "google_compute_network" "vpc" {
  project                 = var.project_id
  name                    = "vpc-${var.environment}"
  auto_create_subnetworks = false
  routing_mode            = "GLOBAL"
}

resource "google_compute_subnetwork" "web" {
  project                  = var.project_id
  name                     = "web-${var.environment}"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range             = "10.10.1.0/24"
  private_ip_google_access = true
log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }
}

resource "google_compute_subnetwork" "app" {
  project                  = var.project_id
  name                     = "app-${var.environment}"
  region                   = var.region
  network                  = google_compute_network.vpc.id
  ip_cidr_range             = "10.10.2.0/24"
  private_ip_google_access = true
log_config {
    aggregation_interval = "INTERVAL_5_SEC"
    flow_sampling        = 0.5
    metadata             = "INCLUDE_ALL_METADATA"
  }  
}

resource "google_compute_global_address" "private_range" {
  project       = var.project_id
  name          = "sql-private-range-${var.environment}"
  purpose       = "VPC_PEERING"
  address_type  = "INTERNAL"
  prefix_length = 16
  network       = google_compute_network.vpc.id
}

resource "google_service_networking_connection" "private_vpc_connection" {
  network                 = google_compute_network.vpc.id
  service                 = "servicenetworking.googleapis.com"
  reserved_peering_ranges = [
    google_compute_global_address.private_range.name
  ]
}

# Example app firewall. This allows TCP/80 from the app subnet only.
# Add a load balancer proxy-only subnet and health-check ranges when
# you implement a load balancer. Avoid broad internet ingress.
resource "google_compute_firewall" "allow_app_http" {
  project   = var.project_id
  name      = "allow-app-http-${var.environment}"
  network   = google_compute_network.vpc.id
  direction = "INGRESS"

  allow {
    protocol = "tcp"
    ports    = ["80"]
  }

  source_ranges = ["10.10.2.0/24"]
  target_tags   = ["app-server"]
}

resource "google_compute_router" "nat_router" {
  project = var.project_id
  name    = "router-${var.environment}"
  region  = var.region
  network = google_compute_network.vpc.id
}

resource "google_compute_router_nat" "nat" {
  project                            = var.project_id
  name                               = "nat-${var.environment}"
  router                             = google_compute_router.nat_router.name
  region                             = var.region
  nat_ip_allocate_option             = "AUTO_ONLY"
  source_subnetwork_ip_ranges_to_nat = "LIST_OF_SUBNETWORKS"

  subnetwork {
    name                    = google_compute_subnetwork.app.id
    source_ip_ranges_to_nat = ["ALL_IP_RANGES"]
  }
}
