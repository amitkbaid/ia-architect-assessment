"""Small, dependency-free filters for fail-closed network input validation."""

from ipaddress import ip_address, ip_network


def platform_valid_ipv4_cidr(value):
    """Return true only for a canonical, non-default-route IPv4 CIDR."""
    try:
        network = ip_network(value, strict=True)
    except (TypeError, ValueError):
        return False
    return network.version == 4 and network.prefixlen > 0


def platform_valid_ipv4_address(value):
    """Return true only for one IPv4 address."""
    try:
        address = ip_address(value)
    except (TypeError, ValueError):
        return False
    return address.version == 4


class FilterModule:
    """Expose filters to Ansible."""

    def filters(self):
        return {
            "platform_valid_ipv4_cidr": platform_valid_ipv4_cidr,
            "platform_valid_ipv4_address": platform_valid_ipv4_address,
        }
