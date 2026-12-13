"""Builds a stand-in Flutter analysis environment WITHOUT the Flutter SDK.

Why: in a sandbox with no Flutter, `dart analyze` cannot resolve Flutter. This
script assembles enough to type-check the app's Flutter and dart:ui usage for
real, using only GitHub and conda-forge downloads:

  * Dart SDK            from conda-forge (the only place a Dart SDK is reachable
                        offline from pub/storage.googleapis.com)
  * Flutter framework   sparse git clone of github.com/flutter/flutter at a tag
  * dart:ui             the engine's lib/ui, copied into the SDK and registered
                        through a `sky_engine` embedder yaml
  * collection, characters, path, typed_data, crypto, vector_math,
    material_color_utilities, meta   from GitHub
  * provider, google_fonts           tiny STUBS generated here (the real ones
                        need many transitive packages)

Packages that cannot be fetched (sqflite, intl, shared_preferences, ...) stay
unresolved; analyze.py filters the noise they cause.

Usage:
    python3 tool/agent/setup_offline_analyzer.py            # full setup (~5 min, ~700 MB)
    python3 tool/agent/setup_offline_analyzer.py --config-only   # just rewrite .dart_tool/package_config.json

Environment:
    CADMUS_ANALYZER_HOME   where everything is built (default ~/.cadmus-analyzer)
    FLUTTER_TAG            Flutter version to use (default 3.41.9, as in the README)
Requires: python3, git, network access to github.com and conda.anaconda.org.
"""
import json, os, re, shutil, subprocess, sys, tarfile, urllib.request, zipfile

ROOT = os.environ.get('CADMUS_ROOT') or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HOME = os.environ.get('CADMUS_ANALYZER_HOME') or os.path.expanduser('~/.cadmus-analyzer')
FLUTTER_TAG = os.environ.get('FLUTTER_TAG', '3.41.9')
SDK = os.path.join(HOME, 'dartsdk')
FLUTTER = os.path.join(HOME, 'flutter')
PK = os.path.join(HOME, 'pk')
SKY = os.path.join(HOME, 'sky_engine')


def sh(cmd, **kw):
    print('+', ' '.join(cmd) if isinstance(cmd, list) else cmd, flush=True)
    subprocess.run(cmd, check=True, **kw)


def fetch(url, dest):
    if os.path.exists(dest):
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    print('download', url, flush=True)
    urllib.request.urlretrieve(url, dest)


def untar(tgz, dest):
    if os.path.isdir(dest) and os.listdir(dest):
        return
    os.makedirs(dest, exist_ok=True)
    with tarfile.open(tgz) as t:
        members = t.getmembers()
        prefix = members[0].name.split('/')[0]
        for m in members:
            m.name = m.name[len(prefix):].lstrip('/')
            if m.name:
                t.extract(m, dest)


def setup_dart_sdk():
    if os.path.exists(os.path.join(SDK, 'bin', 'dart')):
        return
    sh([sys.executable, '-m', 'pip', 'install', '--quiet', '--break-system-packages', 'zstandard'])
    import zstandard
    repodata = os.path.join(HOME, 'repodata.json.zst')
    fetch('https://conda.anaconda.org/conda-forge/linux-64/current_repodata.json.zst', repodata)
    data = json.loads(zstandard.ZstdDecompressor().stream_reader(open(repodata, 'rb')).read())
    pk = {**data.get('packages', {}), **data.get('packages.conda', {})}
    best = sorted((k for k, v in pk.items() if v['name'] == 'dart-sdk'),
                  key=lambda k: [int(x) for x in re.findall(r'\d+', pk[k]['version'])])[-1]
    conda = os.path.join(HOME, best)
    fetch('https://conda.anaconda.org/conda-forge/linux-64/' + best, conda)
    z = zipfile.ZipFile(conda)
    for n in z.namelist():
        if n.startswith('pkg-') and n.endswith('.tar.zst'):
            os.makedirs(SDK, exist_ok=True)
            stream = zstandard.ZstdDecompressor().stream_reader(z.open(n))
            with tarfile.open(fileobj=stream, mode='r|') as t:
                t.extractall(SDK)
    version = pk[best]['version']
    open(os.path.join(SDK, 'version'), 'w').write(version + '\n')
    print('Dart SDK', version, 'ready')


def setup_flutter():
    if not os.path.isdir(os.path.join(FLUTTER, 'packages', 'flutter')):
        sh(['git', 'clone', '--depth', '1', '--branch', FLUTTER_TAG, '--filter=blob:none', '--sparse',
            'https://github.com/flutter/flutter', FLUTTER])
        sh(['git', 'sparse-checkout', 'set', 'packages/flutter', 'engine/src/flutter/lib/ui'], cwd=FLUTTER)
    ui_dst = os.path.join(SDK, 'lib', 'ui')
    if not os.path.isdir(ui_dst):
        shutil.copytree(os.path.join(FLUTTER, 'engine', 'src', 'flutter', 'lib', 'ui'), ui_dst)


def setup_packages():
    for repo, branch, name in (('dart-lang/core', 'main', 'core'),
                               ('google/vector_math.dart', 'master', 'vector_math'),
                               ('material-foundation/material-color-utilities', 'main', 'mcu')):
        tgz = os.path.join(PK, name + '.tgz')
        fetch(f'https://codeload.github.com/{repo}/tar.gz/refs/heads/{branch}', tgz)
        untar(tgz, os.path.join(PK, name))
    meta = os.path.join(PK, 'meta', 'lib')
    os.makedirs(meta, exist_ok=True)
    for f in ('meta.dart', 'meta_meta.dart'):
        fetch('https://raw.githubusercontent.com/dart-lang/sdk/main/pkg/meta/' + 'lib/' + f, os.path.join(meta, f))
    open(os.path.join(PK, 'meta', 'pubspec.yaml'), 'w').write('name: meta\nenvironment:\n  sdk: ^3.0.0\n')


def write_stubs():
    # provider: only what Cadmus uses.
    d = os.path.join(PK, 'provider', 'lib'); os.makedirs(d, exist_ok=True)
    open(os.path.join(d, 'provider.dart'), 'w').write('''// Analysis stub for `provider`.
import 'package:flutter/widgets.dart';
class Provider<T> { static T of<T>(BuildContext context, {bool listen = true}) => throw UnimplementedError(); }
extension ReadContext on BuildContext { T read<T>() => throw UnimplementedError(); }
extension WatchContext on BuildContext { T watch<T>() => throw UnimplementedError(); }
extension SelectContext on BuildContext { R select<T, R>(R Function(T value) selector) => throw UnimplementedError(); }
class ChangeNotifierProvider<T extends ChangeNotifier?> extends StatelessWidget {
  const ChangeNotifierProvider({super.key, required this.create, this.child});
  const ChangeNotifierProvider.value({super.key, required T value, this.child}) : create = null;
  final T Function(BuildContext context)? create; final Widget? child;
  @override Widget build(BuildContext context) => child ?? const SizedBox();
}
class MultiProvider extends StatelessWidget {
  const MultiProvider({super.key, required this.providers, this.child});
  final List<Widget> providers; final Widget? child;
  @override Widget build(BuildContext context) => child ?? const SizedBox();
}
class Consumer<T> extends StatelessWidget {
  const Consumer({super.key, required this.builder, this.child});
  final Widget Function(BuildContext context, T value, Widget? child) builder; final Widget? child;
  @override Widget build(BuildContext context) => const SizedBox();
}
''')
    open(os.path.join(PK, 'provider', 'pubspec.yaml'), 'w').write('name: provider\nenvironment:\n  sdk: ^3.0.0\n')
    # google_fonts: one static method per family the app calls.
    fams = set()
    for r, _, fs in os.walk(os.path.join(ROOT, 'lib')):
        for f in fs:
            if f.endswith('.dart'):
                fams |= set(re.findall(r'GoogleFonts\.([a-zA-Z0-9]+)', open(os.path.join(r, f), encoding='utf8').read()))
    params = ('TextStyle? textStyle, Color? color, Color? backgroundColor, double? fontSize, FontWeight? fontWeight, '
              'FontStyle? fontStyle, double? letterSpacing, double? wordSpacing, TextBaseline? textBaseline, double? height, '
              'Locale? locale, Paint? foreground, Paint? background, List<Shadow>? shadows, List<FontFeature>? fontFeatures, '
              'TextDecoration? decoration, Color? decorationColor, TextDecorationStyle? decorationStyle, double? decorationThickness')
    body = "import 'dart:ui';\nimport 'package:flutter/painting.dart';\n\nclass GoogleFonts {\n"
    for n in sorted(fams):
        if n != 'config' and not n.endswith('TextTheme'):
            body += f'  static TextStyle {n}({{{params}}}) => const TextStyle();\n'
    body += '}\n'
    d = os.path.join(PK, 'google_fonts', 'lib'); os.makedirs(d, exist_ok=True)
    open(os.path.join(d, 'google_fonts.dart'), 'w').write(body)
    open(os.path.join(PK, 'google_fonts', 'pubspec.yaml'), 'w').write('name: google_fonts\nenvironment:\n  sdk: ^3.0.0\n')


def write_sky_engine():
    libs = json.load(open(os.path.join(SDK, 'lib', 'libraries.json')))['vm_common']['libraries']
    lib_dir = os.path.join(SKY, 'lib'); os.makedirs(lib_dir, exist_ok=True)
    y = 'embedded_libs:\n'
    for name, meta in sorted(libs.items()):
        target = name if name != 'ui' else 'ui'
        uri = meta['uri'] if name != 'ui' else 'ui/ui.dart'
        rel = os.path.relpath(os.path.join(SDK, 'lib', uri), lib_dir).replace('\\', '/')
        y += f'  "dart:{target}": "{rel}"\n'
    if 'ui' not in libs:
        rel = os.path.relpath(os.path.join(SDK, "lib", "ui", "ui.dart"), lib_dir).replace('\\', '/')
        y += f'  "dart:ui": "{rel}"\n'
    open(os.path.join(lib_dir, '_embedder.yaml'), 'w').write(y)
    open(os.path.join(SKY, 'pubspec.yaml'), 'w').write('name: sky_engine\nenvironment:\n  sdk: ^3.0.0\n')


def write_package_config():
    def pkg(name, root, lang):
        # Path.as_uri() works on both POSIX and Windows (file:///E:/...).
        from pathlib import Path
        return {'name': name, 'rootUri': Path(root).as_uri(), 'packageUri': 'lib/', 'languageVersion': lang}
    pkgs = [
        pkg('flutter', os.path.join(FLUTTER, 'packages', 'flutter'), '3.9'),
        pkg('characters', os.path.join(PK, 'core', 'pkgs', 'characters'), '3.4'),
        pkg('collection', os.path.join(PK, 'core', 'pkgs', 'collection'), '3.4'),
        pkg('meta', os.path.join(PK, 'meta'), '3.4'),
        pkg('vector_math', os.path.join(PK, 'vector_math'), '3.0'),
        pkg('material_color_utilities', os.path.join(PK, 'mcu', 'dart'), '3.0'),
        pkg('path', os.path.join(PK, 'core', 'pkgs', 'path'), '3.4'),
        pkg('typed_data', os.path.join(PK, 'core', 'pkgs', 'typed_data'), '3.4'),
        pkg('crypto', os.path.join(PK, 'core', 'pkgs', 'crypto'), '3.4'),
        pkg('provider', os.path.join(PK, 'provider'), '3.0'),
        pkg('google_fonts', os.path.join(PK, 'google_fonts'), '3.0'),
        pkg('sky_engine', SKY, '3.9'),
        pkg('cadmus', ROOT, '3.3'),
    ]
    d = os.path.join(ROOT, '.dart_tool'); os.makedirs(d, exist_ok=True)
    json.dump({'configVersion': 2, 'packages': pkgs}, open(os.path.join(d, 'package_config.json'), 'w'), indent=1)


if __name__ == '__main__':
    if '--config-only' not in sys.argv:
        os.makedirs(HOME, exist_ok=True)
        setup_dart_sdk()
        setup_flutter()
        setup_packages()
        write_stubs()
        write_sky_engine()
        # The analyzer caches SDK resolution; clear it after changing the SDK.
        shutil.rmtree(os.path.expanduser('~/.dartServer'), ignore_errors=True)
    else:
        write_stubs()  # cheap; keeps the google_fonts stub in step with the code
    write_package_config()
    if '--config-only' not in sys.argv:
        print('\nDone. Now run: python3 tool/agent/analyze.py')
        print('IMPORTANT: .dart_tool/ is generated. Delete it before zipping or committing.')
