terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = "~> 6.0"
    }
  }
}

provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

# ---------------------------------------------------------------------------
# Variables (Injected dynamically by CloudLabs.ai during lab deployment)
# ---------------------------------------------------------------------------
variable "project_id" {
  description = "GCP Project ID assigned to the candidate by CloudLabs"
  type        = string
}

variable "region" {
  description = "GCP region for the lab resources"
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "GCP zone for the Compute Engine VM"
  type        = string
  default     = "us-central1-a"
}

variable "deployment_id" {
  description = "Unique candidate/lab identifier injected by CloudLabs"
  type        = string
}

variable "custom_image_self_link" {
  description = "projects/omega-healer-226510/global/images/rbi-workshop-image"
  type        = string
  # Example: "projects/my-shared-images-project/global/images/lab-ubuntu-custom-v1"
}

variable "machine_type" {
  description = "Compute Engine machine type"
  type        = string
  default     = "e2-medium"
}

variable "admin_username" {
  description = "Candidate SSH/RDP username"
  type        = string
  default     = "labuser"
}

variable "admin_password" {
  description = "Candidate password (injected by CloudLabs)"
  type        = string
  sensitive   = true
}

# ---------------------------------------------------------------------------
# Networking: VPC, Subnet, Static External IP, and Firewall Rules
# ---------------------------------------------------------------------------
resource "google_compute_network" "lab_vpc" {
  name                    = "vpc-lab-${lower(var.deployment_id)}"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "lab_subnet" {
  name          = "subnet-lab-${lower(var.deployment_id)}"
  ip_cidr_range = "10.10.1.0/24"
  region        = var.region
  network       = google_compute_network.lab_vpc.id
}

# Reserve a static external IPv4 address so the IP persists across VM reboots
resource "google_compute_address" "lab_static_ip" {
  name         = "ip-lab-${lower(var.deployment_id)}"
  region       = var.region
  address_type = "EXTERNAL"
  network_tier = "PREMIUM"
}

# Allow SSH (22), RDP (3389), and Web (80, 443) traffic to tagged VMs
resource "google_compute_firewall" "lab_firewall" {
  name    = "fw-allow-lab-${lower(var.deployment_id)}"
  network = google_compute_network.lab_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22", "80", "443", "3389"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["lab-public-vm"]
}

# ---------------------------------------------------------------------------
# Virtual Machine (Using Custom Image)
# ---------------------------------------------------------------------------
resource "google_compute_instance" "lab_vm" {
  name         = "vm-lab-${lower(var.deployment_id)}"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["lab-public-vm"]

  boot_disk {
    initialize_params {
      image = var.custom_image_self_link
      size  = 50
      type  = "pd-ssd"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.lab_subnet.id

    # Attaches the static public IP to make the VM publicly accessible
    access_config {
      nat_ip = google_compute_address.lab_static_ip.address
    }
  }

  # Optional: Configure password-based SSH login on Linux startup for CloudLabs Guacamole/SSH access
  metadata_startup_script = <<-EOT
    #!/bin/bash
    useradd -m -s /bin/bash ${var.admin_username} || true
    echo "${var.admin_username}:${var.admin_password}" | chpasswd
    usermod -aG sudo ${var.admin_username} || usermod -aG wheel ${var.admin_username} || true
    sed -i 's/^#*PasswordAuthentication no/PasswordAuthentication yes/' /etc/ssh/sshd_config
    systemctl restart sshd || systemctl restart ssh
  EOT
}

# ---------------------------------------------------------------------------
# Outputs (Displayed to the candidate in the CloudLabs Environment Details tab)
# ---------------------------------------------------------------------------
output "vm_public_ip" {
  description = "Public IP address of the candidate VM"
  value       = google_compute_address.lab_static_ip.address
}

output "vm_username" {
  description = "VM Username"
  value       = var.admin_username
}

output "vm_password" {
  description = "VM Password"
  value       = var.admin_password
  sensitive   = true
}