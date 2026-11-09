import hashlib, json, pathlib, subprocess
root = pathlib.Path('D:/work-all/game/server/.ai-sop')
expected = '9a9853d3bcdf4d52ef99181032eb294350c3a36f'
revision = subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],text=True).strip()
assert revision == expected
entries = subprocess.check_output(['git','-C',str(root),'ls-tree','-r','-z',revision]).split(b'\0')
checked, mismatches, declared_line_endings = 0, [], []
for entry in filter(None, entries):
    metadata, path = entry.split(b'\t',1)
    mode, kind, oid = metadata.split()
    if kind != b'blob' or mode == b'120000':
        mismatches.append({'path':path.decode(),'reason':'unsupported object'})
        continue
    content = (root / path.decode()).read_bytes()
    actual = hashlib.sha1(b'blob '+str(len(content)).encode()+b'\0'+content).hexdigest()
    checked += 1
    if actual != oid.decode():
        attributes = subprocess.check_output(['git','-C',str(root),'check-attr','eol','--',path.decode()],text=True).strip()
        blob = subprocess.check_output(['git','-C',str(root),'cat-file','blob',oid.decode()])
        if attributes.endswith(': eol: crlf') and b'\r' not in blob and content == blob.replace(b'\n',b'\r\n'):
            declared_line_endings.append({'path':path.decode(),'attribute':attributes,'rawBytesEqual':False,'onlyDeclaredCrLfConversion':True})
        else: mismatches.append({'path':path.decode(),'reason':'content mismatch'})
print(json.dumps({'revision':revision,'checkedFiles':checked,'rawEqualFiles':checked-len(mismatches)-len(declared_line_endings),'mismatches':mismatches,'declaredLineEndings':declared_line_endings,'method':'raw installed bytes versus committed Git blob IDs; unequal bytes separately checked against explicit eol=crlf and full blob conversion'},ensure_ascii=False,indent=2))
assert not mismatches
