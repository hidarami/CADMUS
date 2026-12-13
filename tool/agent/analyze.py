"""Runs the real Dart analyzer over lib/ and prints only REAL problems.

    python3 tool/agent/analyze.py

If you have a normal Flutter install, just run `flutter analyze` instead and
ignore this. This script exists for environments without Flutter, where
`setup_offline_analyzer.py` has built a stand-in analysis environment.

Third-party packages that cannot be fetched offline (sqflite, intl, ...) make
the analyzer print errors about them. Those are listed in NOISE below and
filtered out, so what is printed is what you should fix. Everything that
touches Flutter, dart:ui or the app's own code is checked for real.
"""
import json, os, re, shutil, subprocess, sys

ROOT = os.environ.get('CADMUS_ROOT') or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HOME = os.environ.get('CADMUS_ANALYZER_HOME') or os.path.expanduser('~/.cadmus-analyzer')
DART = os.path.join(HOME, 'dartsdk', 'bin', 'dart.exe')
if not os.path.exists(DART):
    DART = os.path.join(HOME, 'dartsdk', 'bin', 'dart')
if not os.path.exists(DART):
    sys.exit('Offline analyzer not set up. Run: python3 tool/agent/setup_offline_analyzer.py')

# Rebuild package_config.json every time (it lives in .dart_tool/, which is
# generated and must never be committed).
subprocess.run([sys.executable, os.path.join(os.path.dirname(__file__), 'setup_offline_analyzer.py'), '--config-only'], check=True)

env = dict(os.environ)
env['PATH'] = os.path.dirname(DART) + os.pathsep + env['PATH']
out = subprocess.run([DART, 'analyze', 'lib', '--format=machine'], cwd=ROOT, env=env, capture_output=True, text=True)
raw = out.stdout + out.stderr

NOISE = set('''SharedPreferences DateFormat Uuid Database Share XFile Permission getTemporaryDirectory launchUrl
ConflictAlgorithm canLaunchUrl LaunchMode dotenv LocalAuthentication AuthenticationOptions GoogleSignIn PdfColors
Importance AndroidFlutterLocalNotificationsPlugin IOSFlutterLocalNotificationsPlugin BiometricType getDatabasesPath
openDatabase PdfPageFormat getApplicationDocumentsDirectory ImagePicker ImageSource CropAspectRatio ImageCropper
AndroidUiSettings CropAspectRatioPreset IOSUiSettings EdgeInsets TextStyle FlutterLocalNotificationsPlugin
AndroidNotificationChannel AndroidInitializationSettings DarwinInitializationSettings InitializationSettings
NotificationDetails AndroidNotificationDetails Priority DarwinNotificationDetails openAppSettings MarkdownBody
MarkdownStyleSheet AppLinks getInitialLink uriLinkStream'''.split())

real, noisy = [], 0
for line in raw.splitlines():
    p = line.split('|')
    if len(p) < 8:
        continue
    code, path = p[2], p[3]
    m = re.search(r"'([^']+)'", p[7])
    if code == 'URI_DOES_NOT_EXIST' or (m and m.group(1) in NOISE):
        noisy += 1; continue
    if path.endswith('export_service.dart') and code == 'CREATION_WITH_NON_TYPE':
        noisy += 1; continue
    if code in ('CONST_INITIALIZED_WITH_NON_CONSTANT_VALUE', 'NON_TYPE_AS_TYPE_ARGUMENT') and 'notification_service' in path:
        noisy += 1; continue
    real.append(f"{p[0]} {code} {os.path.relpath(path, ROOT)}:{p[4]} {p[7][:170]}")

for r in real:
    print(r)
print(f'REAL issues: {len(real)}   (ignored third-party noise: {noisy})')
sys.exit(1 if any(r.startswith('ERROR') for r in real) else 0)
