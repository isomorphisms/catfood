import assert from 'node:assert/strict';
import {execFileSync,spawnSync} from 'node:child_process';
import {resolve,join,basename,dirname} from 'node:path';
import {createHash} from 'node:crypto';
import {mkdirSync,readFileSync,writeFileSync,existsSync,readdirSync,cpSync,rmSync,renameSync} from 'node:fs';
const hash=p=>createHash('sha256').update(readFileSync(p)).digest('hex');
const pins=readFileSync('windows/sources.tsv','utf8').trim().split(/\r?\n/).slice(1).map(l=>l.split('\t'));
const root=process.cwd(),out=resolve('_kit'),log=[];
mkdirSync(out,{recursive:true});
const record=(label,value)=>{
  console.log(label,value);log.push([label,value]);writeFileSync(join(out,process.argv[2]+'.json'),JSON.stringify(log,null,2)+'\n');
};
function run(cmd,args,cwd=root,env=process.env){
  const r=spawnSync(cmd,args,{cwd,env,encoding:'utf8',maxBuffer:16*1024*1024,timeout:360000});
  if(r.status!==0){console.error(r.error,r.stderr?.slice(-1600),r.stdout?.slice(-500));throw Error(cmd+' '+args.join(' ')+' failed '+r.status)}
  return r.stdout;
}
function fetchProduct(name,rev){
  const [,repo,,pin]=pins.find(p=>p[0]===name),sha=rev||pin;
  assert.match(sha,/^[0-9a-f]{40}$/);
  const src=resolve('_sources',name);mkdirSync(src,{recursive:true});
  const git=(...args)=>run('git',args,src).trim();
  git('init','-q');git('config','core.autocrlf','false');git('fetch','--no-tags','--depth=1','https://github.com/'+repo+'.git',sha);
  git('checkout','--detach',sha);assert.equal(git('rev-parse','HEAD'),sha);record(name,sha);return src;
}
function wrapper(name,cmd){
  writeFileSync(join(out,name+'.cmd'),'@echo off\r\nsetlocal DisableDelayedExpansion\r\n'+cmd+' %*\r\nexit /b %errorlevel%\r\n');
}
function invoke(name,args,cwd=root){
  const stdout=run('cmd.exe',['/d','/c',join(out,name+'.cmd'),...args],cwd);
  record(name,stdout.trim().slice(0,190));return stdout;
}
function python(){
  const irk=fetchProduct('irk'),target=join(out,'irk');
  for(const p of ['normalize_syntax.py','runtime'])cpSync(join(irk,p),join(target,p),{recursive:true});
  const wheels=resolve('_ia'),wheel=join(wheels,readdirSync(wheels).find(p=>p.endsWith('.whl')));
  const packages=join(out,'packages');
  run('py.exe',['-3.12','-X','utf8','-m','pip','install','--disable-pip-version-check','--no-compile','--only-binary=:all:','-t',packages,'-r',join(target,'windows-requirements.txt'),wheel,'csvkit==2.2.0','--find-links',resolve('_csv')]);
  rmSync(join(packages,'Scripts'),{recursive:true,force:true});
  writeFileSync(join(out,'ithon/runtime/python312._pth'),'python312.zip\r\n.\r\n..\\..\\packages\r\n..\\..\\irk\r\nimport site\r\n');
  const runtime='"%~dp0ithon\\runtime\\python.exe" -B -X utf8 ';
  wrapper('irk',runtime+'"%~dp0irk\\irk.py"');
  wrapper('ia',runtime+'-m internetarchive.cli.ia');
  for(const name of ['csvclean','csvcut','csvformat','csvgrep','csvjoin','csvjson','csvlook','csvpy','csvsort','csvsql','csvstack','csvstat','in2csv','sql2csv'])wrapper(name,runtime+'-m csvkit.utilities.'+name);
  wrapper('ithon',runtime+'"%~dp0ithon\\ithon_host.py"');
  assert.equal(invoke('ithon',['ithon\\examples\\optiplex.pi'],out).trim(),'24');
  assert.match(invoke('ithon',['check_signed_gaps.pi'],join(out,'computer-science/signed-gaps')),/PASS signed gaps/);
  invoke('irk',['examples\\downsize_image.irk','-o','replay.R'],target);
  assert.equal(hash(join(target,'replay.R')),hash(join(target,'downsize.R')));
  rmSync(join(target,'replay.R'));
  run(join(out,'ithon/runtime/python.exe'),['-B','-X','utf8','-m','unittest','discover','-s','tests'],target);
  record('irk','portable tests and byte-exact downsize.R');
  invoke('ia',['--version']);writeFileSync('sample.csv','x,y\n2,3\n');
  assert.equal(invoke('csvcut',['-c','y','sample.csv']).trim().replaceAll('\r',''),'y\n3');
  record('packages',readdirSync(packages).filter(x=>x.endsWith('.dist-info')));
}
function lua(){
  const home='C:\\msys64',pacman=join(home,'usr/bin/pacman.exe'),name='mingw-w64-ucrt-x86_64-lua';
  const env={...process.env,MSYSTEM:'UCRT64',PATH:join(home,'usr/bin')+';'+process.env.PATH};
  record('package',run(pacman,['-Sy','--noconfirm',name],root,env).slice(-350));
  record('version',run(pacman,['-Q',name],root,env).trim());
  const list=run(pacman,['-Qlq',name],root,env).split(/\r?\n/).filter(p=>/\/bin\/.*\.(exe|dll)$|\/share\/licenses\/.+[^/]$/.test(p));
  for(const p of list)cpSync(join(home,p),join(out,basename(p)),{recursive:true});
  const files=readdirSync(out);
  for(const p of ['lua','luac']){
    const bin=files.find(f=>f.match(new RegExp('^'+p+'[0-9.]*\\.exe$')));
    if(bin&&bin!==p+'.exe')cpSync(join(out,bin),join(out,p+'.exe'));
  }
  const minimal={...process.env,PATH:process.env.SystemRoot+'\\System32'};
  assert.equal(run(join(out,'lua.exe'),['-e','print(6*7)'],out,minimal).trim(),'42');
  writeFileSync(join(out,'sample.lua'),'print(6*7)\n');
  run(join(out,'luac.exe'),['-p','sample.lua'],out,minimal);record('lua','42 + luac parse');
}
function compile(){
  const base='idric-linux-x86_64-94dfd99bd3e376507fedc8611053b7173b2519f0';
  const archive=resolve('_archive',base+'.tar.gz');
  assert.equal(hash(archive),'eb3111f978a45c20871205967f63f5b61f5a48a53c00f3b7174b9b9834c4b6e6');
  run('tar',['-xzf',archive]);const compiler=resolve(base,'bin/idric'),env={...process.env,IDRIS2_CG:'node'};
  const publish=(src,name,folder)=>{
    const dst=join(out,folder,name+'.cjs');mkdirSync(dirname(dst),{recursive:true});
    cpSync(join(src,'build/exec',name),dst);record(name,hash(dst));
    writeFileSync(join(out,folder,name+'.cmd'),'@echo off\r\nsetlocal DisableDelayedExpansion\r\n"%~dp0..\\node\\node.exe" "%~dp0'+name+'.cjs" %*\r\nexit /b %errorlevel%\r\n');
  };
  const group=(name,fn)=>{try{fn()}catch(e){console.error(e);record(name,'FAILED');process.exitCode=1}};
  group('fieldmouse',()=>{const src=fetchProduct('fieldmouse');run(compiler,['--build','fieldmouse.ipkg'],src,env);publish(src,'fieldmouse','fieldmouse')});
  group('icky-pr4',()=>{const src=fetchProduct('icky','4165c6af32cd6f0e220eb59434129ab7cf790508');run(compiler,['--build','icky-parser.ipkg'],src,env);publish(src,'icky-parser','icky-pr4')});
  group('Idric-Net',()=>{
    const src=fetchProduct('Idric-Net');
    run(compiler,['--build','idric-net.ipkg'],src,env);
    for(const [file,name] of [['tests/NetworkTests.idric','idric-net-tests'],['tests/SMSTests.idric','idric-net-sms-tests'],['tools/SmsRequest.idric','idric-sms-request']]){
      run(compiler,['--cg','node',file,'-o',name],src,env);publish(src,name,'idric-net');
    }
    const api=join(fetchProduct('idric-cli'),'examples/autogenerated/indeed-transport-server');
    const paths=run(resolve(base,'bin/idric-env'),['printenv','IDRIS2_PATH']).trim();
    const scheme=resolve(base,'chez-10.4.1/bin/scheme'),app=resolve(base,'compiler/build/exec/idris2_app/idris2.so');
    run(resolve(base,'bin/idric-env'),['env','IDRIS2_PATH='+join(src,'build/ttc')+':'+paths,scheme,'--program',app,'--cg','node','RequestCheck.idric','-o','indeed-request-check'],api,env);
    publish(api,'indeed-request-check','idric-cli');
  });
  group('shader-example',()=>{
    const src=fetchProduct('idris-shader-backend');
    for(const [pkg,exe] of [['generate','idris-glsl-es-generate'],['tests','idris-glsl-es-tests']]){
      run(compiler,['--build',pkg+'.ipkg'],src,env);publish(src,exe,'shader-example');
    }
  });
}
function test(){
  for(const [p,q] of [['fieldmouse','answer.js'],['idric-cli','query.http']]){
    const path=join(out,p,'examples',q);
    mkdirSync(dirname(path),{recursive:true});
    writeFileSync(path,readFileSync(join('windows/fixtures',q),'utf8').replace(/\r?\n/g,q==='query.http'?'\r\n':'\n'));
  }
  const test=(folder,exe,args,check)=>{
    const dir=join(out,folder);const s=invoke(folder+'\\'+exe,args,dir);assert.match(s,check);
  };
  test('fieldmouse','fieldmouse',['examples\\answer.js'],/^42\s*$/);
  test('icky-pr4','icky-parser',['--identity-v3'],/\S/);
  test('idric-net','idric-net-tests',[],/ok   transport result/);
  test('idric-net','idric-net-sms-tests',[],/ok   fake transport/);
  test('idric-cli','indeed-request-check',['examples\\query.http'],/PASS/);
  mkdirSync(join(out,'shader-example/generated'),{recursive:true});
  test('shader-example','idris-glsl-es-generate',[],/[\s\S]*/);
  const frag=join(out,'shader-example/generated/sphere.frag');
  assert.match(readFileSync(frag,'utf8'),/void main/);record('sphere.frag',hash(frag));
}
switch(process.argv[2]){case 'python':python();break;case 'lua':lua();break;case 'compile':compile();break;case 'test':test();break;default:throw Error('mode')}
