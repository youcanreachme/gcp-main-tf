terraform {
  required_providers {
    google = {
      source  = "hashicorp/google"
      version = ">= 4.50.0, < 6.0.0"
    }
  }
  backend "azurerm" {}
}
provider "google" {
  project = var.project_id
  region  = var.region
  zone    = var.zone
}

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
  description = "Full URI of custom GCP image"
  type        = string
  default     = "projects/omega-healer-226510/global/images/rbi-workshop-image"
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

# Sanitize deployment_id to strictly match GCP naming rules (lowercase, digits, hyphens only)
locals {
  safe_id = substr(replace(lower(var.deployment_id), "/[^a-z0-9-]/", "-"), 0, 20)
}

resource "google_compute_network" "lab_vpc" {
  name                    = "vpc-lab-${local.safe_id}"
  auto_create_subnetworks = false
}

resource "google_compute_subnetwork" "lab_subnet" {
  name          = "subnet-lab-${local.safe_id}"
  ip_cidr_range = "10.10.1.0/24"
  region        = var.region
  network       = google_compute_network.lab_vpc.id
}

resource "google_compute_address" "lab_static_ip" {
  name         = "ip-lab-${local.safe_id}"
  region       = var.region
  address_type = "EXTERNAL"
  network_tier = "PREMIUM"
}

resource "google_compute_firewall" "lab_firewall" {
  name    = "fw-allow-lab-${local.safe_id}"
  network = google_compute_network.lab_vpc.name

  allow {
    protocol = "tcp"
    ports    = ["22", "80", "443", "3389"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["lab-public-vm"]
}

resource "google_compute_instance" "lab_vm" {
  name         = "vm-lab-${local.safe_id}"
  machine_type = var.machine_type
  zone         = var.zone
  tags         = ["lab-public-vm"]

  boot_disk {
    initialize_params {
      image = var.custom_image_self_link
      type  = "pd-ssd"
    }
  }

  network_interface {
    subnetwork = google_compute_subnetwork.lab_subnet.id

    access_config {
      nat_ip = google_compute_address.lab_static_ip.address
    }
  }

  metadata_startup_script = <<-EOT
    #!/bin/bash
    useradd -m -s /bin/bash ${var.admin_username} || true
    echo "${var.admin_username}:${var.admin_password}" | chpasswd
    usermod -aG sudo ${var.admin_username} || usermod -aG wheel ${var.admin_username} || true
    sed -i 's/^#*PasswordAuthentication no/PasswordAuthentication yes/' /etc/ssh/sshd_config
    systemctl restart sshd || systemctl restart ssh
  EOT
}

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
