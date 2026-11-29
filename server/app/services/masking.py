import hashlib
import ipaddress


def mask_ip(ip: str) -> str:
    """IPv4 keeps the first three octets, IPv6 the first four groups."""
    address = ipaddress.ip_address(ip)
    if isinstance(address, ipaddress.IPv4Address):
        first, second, third, _ = address.exploded.split(".")
        return f"{first}.{second}.{third}.x"
    groups = address.exploded.split(":")
    return ":".join(groups[:4]) + "::x"


def hash_ip(ip: str, salt: str) -> str:
    return hashlib.sha256(f"{salt}{ip}".encode()).hexdigest()