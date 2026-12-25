import sys, os, zipfile, hashlib, urllib.request, concurrent.futures as cf
root, ver = sys.argv[1], sys.argv[2]
lines=[l.strip() for l in open(os.path.join(root,'manifest'))][1:]
pk=[(lines[i],lines[i+1]) for i in range(0,len(lines),4) if lines[i].endswith('.zip')]
M={'StudioFonts':'StudioFonts','RobloxStudio':'','redist':'','Libraries':'','LibrariesQt5':'','WebView2':'','shaders':'shaders','ssl':'ssl',
'WebView2RuntimeInstaller':'WebView2RuntimeInstaller','Plugins':'Plugins','BuiltInPlugins':'BuiltInPlugins',
'BuiltInStandalonePlugins':'BuiltInStandalonePlugins','ApplicationConfig':'ApplicationConfig',
'content-platform-fonts':'PlatformContent/pc/fonts','content-platform-dictionaries':'PlatformContent/pc/shared_compression_dictionaries',
'content-terrain':'PlatformContent/pc/terrain','content-textures3':'PlatformContent/pc/textures','content-textures2':'content/textures',
'content-api-docs':'content/api_docs','extracontent-luapackages':'ExtraContent/LuaPackages'}
app=os.path.realpath(os.path.join(root,'app'))
def get(p):
    name,md5=p
    f=os.path.join(root,'dl',name)
    urllib.request.urlretrieve(f'https://setup.rbxcdn.com/{ver}-{name}',f)
    assert hashlib.md5(open(f,'rb').read()).hexdigest()==md5, name
    k=name[:-4]
    if k in M: d=M[k]
    else:
        a,b=k.split('-',1)
        d={'content':'content','extracontent':'ExtraContent','studiocontent':'StudioContent'}[a]+'/'+b
    with zipfile.ZipFile(f) as z:
        for i in z.infolist():
            n=i.filename.replace('\\','/').lstrip('/')
            if not n: continue
            out=os.path.realpath(os.path.join(app,d,n))
            assert out==app or out.startswith(app+os.sep), n
            if n.endswith('/'): os.makedirs(out,exist_ok=True); continue
            os.makedirs(os.path.dirname(out),exist_ok=True)
            open(out,'wb').write(z.read(i))
    return name
with cf.ThreadPoolExecutor(8) as ex:
    print(len(list(ex.map(get,pk))),'packages')
open(os.path.join(app,'AppSettings.xml'),'w').write('<?xml version="1.0" encoding="UTF-8"?>\n<Settings><ContentFolder>content</ContentFolder><BaseUrl>http://www.roblox.com</BaseUrl></Settings>\n')
