"""Keep libpq connection settings available after FastCGI changes request env."""

import configparser
import os
from pathlib import Path
import pwd


source = Path("/config/pg_service.conf")
if source.exists():
    service = configparser.ConfigParser(interpolation=None)
    service.read(source)
    if "dbs2_c2" not in service:
        raise ValueError("The service file must define [dbs2_c2]")
    for parameter, variable in (("user", "PGUSER"), ("password", "PGPASSWORD")):
        value = os.environ.get(variable, "")
        if "\n" in value or "\r" in value:
            raise ValueError(f"{variable} cannot contain a line break")
        if value:
            service["dbs2_c2"][parameter] = value
    account = pwd.getpwnam("www-data")
    directory = Path("/run/dbs2")
    directory.mkdir(mode=0o700, exist_ok=True)
    os.chown(directory, account.pw_uid, account.pw_gid)
    # The default per-user file also covers providers that do not retain PGSERVICEFILE.
    for destination in (directory / "pg_service.conf", Path(account.pw_dir) / ".pg_service.conf"):
        with destination.open("w", encoding="utf-8") as stream:
            service.write(stream, space_around_delimiters=False)
        destination.chmod(0o600)
        os.chown(destination, account.pw_uid, account.pw_gid)
