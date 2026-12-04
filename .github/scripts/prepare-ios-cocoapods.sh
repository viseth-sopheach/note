#!/usr/bin/env bash
set -euo pipefail

python3 - <<'PY'
import json
from pathlib import Path

metadata_path = Path('.flutter-plugins-dependencies')
if not metadata_path.is_file():
    raise SystemExit('::error::flutter pub get did not generate .flutter-plugins-dependencies')

metadata = json.loads(metadata_path.read_text())
plugins = metadata.get('plugins', {}).get('ios', [])
plugin = next((item for item in plugins if item.get('name') == 'google_mlkit_commons'), None)
if plugin is None:
    raise SystemExit('::error::google_mlkit_commons is missing from generated iOS plugin metadata')

plugin_path = Path(plugin['path']) / 'ios' / 'google_mlkit_commons'
if not (plugin_path / 'Package.swift').is_file():
    raise SystemExit('::error::google_mlkit_commons Swift package manifest was not found')

# The project enables SwiftPM in pubspec.yaml and flutter config. Make that
# setting explicit in the generated metadata consumed by Flutter's Pod helper.
metadata.setdefault('swift_package_manager_enabled', {})['ios'] = True
metadata_path.write_text(json.dumps(metadata, indent=2) + '\n')
print('Confirmed google_mlkit_commons will be resolved with Swift Package Manager.')
PY
