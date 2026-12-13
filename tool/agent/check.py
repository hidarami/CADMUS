"""Fast static checks for Cadmus that need no Flutter SDK.

Run from anywhere:   python3 tool/agent/check.py [regex ...]

Checks (all must print 0 problems):
  1. Syntax: every lib/ and test/ file parses (dart format).
  2. Relative imports resolve to real files.
  3. Optional: pass regexes as arguments to prove a deleted symbol is gone.
  4. Calls like appState.x / palette.x / editorState.x use members that exist.
  5. Unused project imports (heuristic).
  6. Private types (_Foo) used in a file are defined in that file.
  7. Project classes used in a file are imported (or defined) there.
  8. ClassName.member, X.instance.member and context.read<X>().member exist.

These caught real mistakes (a file truncated by a bad regex, a deleted getter
that was still used). They do NOT type-check Flutter code: use
`python3 tool/agent/analyze.py` (offline analyzer) or `flutter analyze`.
"""
import os, re, shutil, subprocess, sys

# Repo root = two levels up from tool/agent/. Override with CADMUS_ROOT.
root=os.environ.get('CADMUS_ROOT') or os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
HOME=os.environ.get('CADMUS_ANALYZER_HOME') or os.path.expanduser('~/.cadmus-analyzer')
env=dict(os.environ)
# Use `dart` from PATH (a real Flutter install has one), else the offline SDK.
if not shutil.which('dart') and os.path.exists(os.path.join(HOME,'dartsdk','bin','dart')):
    env['PATH']=os.path.join(HOME,'dartsdk','bin')+os.pathsep+env['PATH']
bad=0
files=[]
for d in ('lib','test'):
    for r,_,fs in os.walk(os.path.join(root,d)):
        for f in fs:
            if f.endswith('.dart'): files.append(os.path.join(r,f))
# syntax
DART_CMD = shutil.which('dart', path=env['PATH'])
if not DART_CMD:
    sys.exit('No `dart` found. Install Flutter (it includes dart), or run: '
             'python3 tool/agent/setup_offline_analyzer.py')
res=subprocess.run([DART_CMD,'format','--output=none']+files,cwd=root,env=env,capture_output=True,text=True)
out=res.stdout+res.stderr
if 'could not be parsed' in out or 'Could not format' in out:
    print(out[:3000]); bad+=1
# imports resolve
for f in files:
    s=open(f,encoding='utf8').read()
    for m in re.finditer(r"^(?:import|export|part)\s+'([^']+)'",s,re.M):
        p=m.group(1)
        if p.startswith('dart:'): continue
        if p.startswith('package:cadmus/'):
            t=os.path.join(root,'lib',p[len('package:cadmus/'):])
        elif p.startswith('package:'): continue
        else: t=os.path.normpath(os.path.join(os.path.dirname(f),p))
        if not os.path.exists(t):
            print('MISSING IMPORT',os.path.relpath(f,root),'->',p); bad+=1
# banned names (pass extra names as args)
for name in sys.argv[1:]:
    for f in files:
        s=open(f,encoding='utf8').read()
        if re.search(name,s): print('STILL REFERENCES',name,'in',os.path.relpath(f,root)); bad+=1
print('check done, problems:',bad)

# ───────── extra checks ─────────
def class_members(path, cls):
    s=open(path,encoding='utf8').read()
    i=s.index('class '+cls)
    # crude: members are identifiers followed by ( or ; or = or get/set at 2-space indent
    body=s[i:]
    names=set(re.findall(r'^  (?:static\s+)?(?:final\s+)?(?:const\s+)?(?:late\s+)?[\w<>?,\s\(\)\.]*?\b(?:get|set)\s+(\w+)',body,re.M))
    names|=set(re.findall(r'^  (?:static\s+)?(?:Future<[^>]*>|Future|void|bool|int|double|String\??|List<[^>]*>|Map<[^>]*>|Set<[^>]*>|[A-Z]\w*\??)\s+(\w+)\s*\(',body,re.M))
    names|=set(re.findall(r'^  (?:static\s+)?(?:final\s+|late\s+)*(?:[A-Za-z_<>?,\.\(\) ]+?)\s+(\w+)\s*(?:=|;)',body,re.M))
    names|={'notifyListeners','addListener','removeListener','dispose','hasListeners'}
    return names

import itertools
CLASSES={
 'AppState':('lib/providers/app_state.dart',[r'appState',r'app',r'widget\.appState',r'context\.(?:read|watch)<AppState>\(\)']),
 'PaletteState':('lib/providers/palette_state.dart',[r'atmo',r'palette',r'context\.(?:read|watch)<PaletteState>\(\)']),
 'EditorState':('lib/providers/editor_state.dart',[r'editorState',r'context\.(?:read|watch)<EditorState>\(\)']),
}
for cls,(rel,vars_) in CLASSES.items():
    mem=class_members(os.path.join(root,rel),cls)
    pat=re.compile(r'(?<![\w\.])(?:'+'|'.join(vars_)+r')\??\.(\w+)')
    for f in files:
        s=open(f,encoding='utf8').read()
        for m in pat.finditer(s):
            n=m.group(1)
            if n not in mem:
                print('UNKNOWN MEMBER',cls+'.'+n,'in',os.path.relpath(f,root)); bad+=1

# unused project-local imports (heuristic)
def toplevel_names(path):
    s=open(path,encoding='utf8').read()
    n=set(re.findall(r'^(?:abstract\s+|sealed\s+|final\s+|base\s+|mixin\s+)*(?:class|enum|mixin|typedef|extension)\s+(\w+)',s,re.M))
    n|=set(re.findall(r'^(?:const|final|var)\s+(?:[\w<>?,]+\s+)?(\w+)\s*=',s,re.M))
    n|=set(re.findall(r'^(?!import|export|part|class|enum|typedef|extension|mixin|abstract|const|final|var|@|return|if|for|while)(?:[A-Za-z_][\w<>?,\.]*\s+)+(\w+)\s*\(',s,re.M))
    return n
for f in files:
    s=open(f,encoding='utf8').read()
    for m in re.finditer(r"^import\s+'((?:\.\.?/)[^']+)'(?:\s+(?:as|show|hide)[^;]*)?;",s,re.M):
        p=m.group(1)
        t=os.path.normpath(os.path.join(os.path.dirname(f),p))
        if not os.path.exists(t): continue
        names=toplevel_names(t)
        if not names: continue
        if 'show ' in m.group(0): continue
        body=s.replace(m.group(0),'')
        if not any(re.search(r'\b'+re.escape(n)+r'\b',body) for n in names):
            print('UNUSED IMPORT?',os.path.relpath(f,root),'->',p); bad+=1
print('extra checks done, total problems:',bad)

# ───────── private symbols must be defined in the same file ─────────
for f in files:
    s=open(f,encoding='utf8').read()
    code=re.sub(r"//[^\n]*","",s)
    code=re.sub(r"'(?:[^'\\\n]|\\.)*'","''",code)
    used=set(re.findall(r'\b(_[A-Z]\w*)\b',code))
    for n in used:
        if not re.search(r'\b(?:class|enum|mixin|typedef|extension)\s+'+re.escape(n)+r'\b',s):
            print('UNDEFINED PRIVATE TYPE',n,'in',os.path.relpath(f,root)); bad+=1
print('private check done, total problems:',bad)

# ───────── project classes used must be imported (or defined) ─────────
defs={}
for f in files:
    if not f.startswith(os.path.join(root,'lib')): continue
    s=open(f,encoding='utf8').read()
    for m in re.finditer(r'^(?:abstract\s+|sealed\s+|final\s+|base\s+|mixin\s+)*(?:class|enum|mixin|typedef|extension\s+type)\s+([A-Z]\w*)',s,re.M):
        defs.setdefault(m.group(1),set()).add(f)
def strip(s):
    s=re.sub(r'//[^\n]*','',s)
    s=re.sub(r"'''.*?'''",'',s,flags=re.S)
    s=re.sub(r"'(?:[^'\\\n]|\\.)*'","''",s)
    s=re.sub(r'"(?:[^"\\\n]|\\.)*"','""',s)
    return s
def imports_of(f,s):
    out=set()
    for m in re.finditer(r"^(?:import|export)\s+'([^']+)'",s,re.M):
        p=m.group(1)
        if p.startswith('dart:'): continue
        if p.startswith('package:cadmus/'): t=os.path.normpath(os.path.join(root,'lib',p[len('package:cadmus/'):]))
        elif p.startswith('package:'): continue
        else: t=os.path.normpath(os.path.join(os.path.dirname(f),p))
        out.add(t)
    return out
for f in files:
    s=open(f,encoding='utf8').read()
    code=strip(s)
    imps=imports_of(f,s)
    # also follow one level of 'export'
    for t in list(imps):
        if os.path.exists(t):
            ts=open(t,encoding='utf8').read()
            imps|=imports_of(t,ts) if re.search(r"^export\s",ts,re.M) else set()
    for name,where in defs.items():
        if f in where: continue
        if not re.search(r'(?<![\w\.])'+name+r'\b',code): continue
        if not (where & imps):
            # name might be shadowed by a Flutter type with same name; report anyway
            print('MISSING IMPORT FOR',name,'in',os.path.relpath(f,root),'(defined in',','.join(os.path.relpath(w,root) for w in where)+')'); bad+=1
print('import-usage check done, total problems:',bad)

# ───────── ClassName.member must exist for project classes ─────────
def all_members(path, cls):
    s=open(path,encoding='utf8').read()
    m=re.search(r'(?:abstract\s+|sealed\s+|final\s+|base\s+|mixin\s+)*(?:class|enum|mixin)\s+'+cls+r'\b[^{]*\{',s)
    if not m: return None
    i=m.end(); d=1; j=i
    while d>0 and j<len(s):
        c=s[j]
        if c=='{': d+=1
        elif c=='}': d-=1
        j+=1
    body=s[i:j]
    names=set(re.findall(r'\b([A-Za-z_]\w*)\b',body))   # permissive: any identifier in the class body
    # enum values
    return names
members_cache={}
for f in files:
    s=open(f,encoding='utf8').read()
    code=strip(s)
    for m in re.finditer(r'(?<![\w\.])([A-Z]\w*)\.([a-zA-Z_]\w*)',code):
        cls,mem=m.group(1),m.group(2)
        if cls not in defs or f in defs[cls]: 
            if cls in defs and f in defs[cls]: pass
            else: continue
        where=sorted(defs[cls])[0]
        key=(where,cls)
        if key not in members_cache: members_cache[key]=all_members(where,cls)
        names=members_cache[key]
        if names is None: continue
        if mem in ('new','toString','hashCode','runtimeType','values','name','index'): continue
        if mem not in names:
            print('NO SUCH MEMBER',cls+'.'+mem,'in',os.path.relpath(f,root)); bad+=1
print('class-member check done, total problems:',bad)

# ───────── X.instance.member and context.read/watch<X>().member ─────────
for f in files:
    s=open(f,encoding='utf8').read()
    code=strip(s)
    pats=[r'(?<![\w\.])([A-Z]\w*)\.instance\.([a-zA-Z_]\w*)', r'context\.(?:read|watch)<([A-Z]\w*)>\(\)\.([a-zA-Z_]\w*)', r'Provider\.of<([A-Z]\w*)>\([^)]*\)\.([a-zA-Z_]\w*)']
    for pat in pats:
        for m in re.finditer(pat,code):
            cls,mem=m.group(1),m.group(2)
            if cls not in defs: continue
            where=sorted(defs[cls])[0]
            key=(where,cls)
            if key not in members_cache: members_cache[key]=all_members(where,cls)
            names=members_cache[key]
            if names is None: continue
            base=names|{'notifyListeners','addListener','removeListener','dispose','hasListeners'}
            if mem not in base:
                print('NO SUCH MEMBER',cls+'.'+mem,'in',os.path.relpath(f,root)); bad+=1
print('instance-member check done, total problems:',bad)
