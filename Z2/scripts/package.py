"""Run the dbs2-z2-geo-v2 package's own verify/restore, also on Windows.

The package code assumes macOS/Linux in two places:
1. base_verify.verify_files compares SHA256SUMS paths (assets/x.tif) with
   str(Path) paths, which use backslashes on Windows (assets\\x.tif), so every
   file in a subfolder is reported as unexpected. Fixed with POSIX-style paths.
2. Windows psql writes its stdout in text mode (each \\n becomes \\r\\n), so
   every table CSV hash differs from the manifest. Fixed by undoing exactly
   that translation, on Windows only.
The checksums, restore and database checks are otherwise the unchanged package code.
"""
import argparse
import os
import subprocess
import sys
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('command', choices=['verify', 'restore'])
    parser.add_argument('--bundle', type=Path, required=True, help='extracted dbs2-z2-geo-v2 folder')
    parser.add_argument('--database', help='verify: also check this DB; restore: new DB name')
    args = parser.parse_args()
    bundle = args.bundle.resolve()
    sys.dont_write_bytecode = True  # leave no __pycache__ inside the package
    sys.path.insert(0, str(bundle))
    import base_verify

    def verify_files(root):
        # Same as base_verify.verify_files except .as_posix() for the disk listing.
        entries = (root / 'SHA256SUMS').read_text(encoding='utf-8').splitlines()
        if not entries:
            raise RuntimeError('SHA256SUMS is empty')
        seen = set()
        for entry in entries:
            expected, relative = entry.split('  ', 1)
            path = (root / relative).resolve()
            if not path.is_relative_to(root.resolve()) or relative in seen:
                raise RuntimeError(f'Invalid checksum path: {relative}')
            seen.add(relative)
            if base_verify.sha256_file(path) != expected:
                raise RuntimeError(f'File checksum mismatch: {relative}')
        actual = {
            path.relative_to(root).as_posix() for path in root.rglob('*')
            if path.is_file() and path.name != 'SHA256SUMS'
            and '__pycache__' not in path.parts
        }
        if actual != seen:
            raise RuntimeError(f'Unexpected or unchecked files: {actual ^ seen}')
        return len(entries)

    base_verify.verify_files = verify_files

    if os.name == 'nt':
        original_run_sql = base_verify.run_sql

        def run_sql(database, query, *, output=None, **kwargs):
            # Text mode only adds \r before each \n, so replacing \r\n with \n restores the bytes.
            data = original_run_sql(database, query, **kwargs).replace(b'\r\n', b'\n')
            if output is None:
                return data
            output.write(data)  # callers that pass a stream read the result from it
            return None

        base_verify.run_sql = run_sql
    import restore
    import verify

    sys.argv = [args.command, '--bundle', str(bundle)]
    if args.database:
        sys.argv += ['--database', args.database]
    elif args.command == 'restore':
        parser.error('restore requires --database')
    (restore if args.command == 'restore' else verify).main()


if __name__ == '__main__':
    try:
        main()
    except (RuntimeError, OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f'ERROR: {error}', file=sys.stderr)
        sys.exit(1)
