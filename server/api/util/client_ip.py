from ipaddress import ip_address

from flask import request


def get_client_ip() -> str | None:
    '''Read the address set by Nginx for query logging.'''

    address = request.headers.get('X-Real-IP', '')
    if '%' in address:
        return None

    try:
        return str(ip_address(address))
    except ValueError:
        return None
