terraform {
  required_version = ">= 0.14.0"
  required_providers {
    openstack = {
      source  = "terraform-provider-openstack/openstack"
      version = "~> 1.54.1"
    }
  }
}

provider "openstack" {
  auth_url                      = "https://cloud.crplab.ru:5000"
  region                        = "RegionOne"
  application_credential_id     = var.app_cred_id
  application_credential_secret = var.app_cred_secret
}

resource "openstack_networking_secgroup_v2" "sg" {
  name = "mhq-app-sg"
}

resource "openstack_networking_secgroup_rule_v2" "sg_ssh_rule" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.sg.id
}

resource "openstack_networking_secgroup_rule_v2" "sg_http_rule" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 80
  port_range_max    = 80
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.sg.id
}

resource "openstack_compute_instance_v2" "app_server" {
  name            = "mhq-app-server"
  image_name      = var.image_name
  flavor_name     = var.server_flavor
  key_pair        = var.key_pair
  security_groups = [openstack_networking_secgroup_v2.sg.name]

  network {
    name = var.network_name
  }
}