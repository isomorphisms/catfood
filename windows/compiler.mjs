import {resolve,join,dirname,basename} from 'node:path';
import {execFileSync} from 'node:child_process';
import {readFileSync,writeFileSync,cpSync,existsSync,readdirSync,mkdirSync} from 'node:fs';
import {createHash} from 'node:crypto';
import assert from 'node:assert/strict';
const kit=resolve('_compiler');
const run=(cmd,args,options={})=>execFileSync(cmd,args,{timeout:300000,encoding:'utf8',...options});
const hash=p=>createHash('sha256').update(readFileSync(p)).digest('hex');
const paths=['prelude','base','linear','network','contrib','test'];
const rev='94dfd99bd3e376507fedc8611053b7173b2519f0';
if(process.argv[2]==='build'){
  const archive=resolve('_archive','idric-linux-x86_64-'+rev+'.tar.gz');
  assert.equal(hash(archive),'eb3111f978a45c20871205967f63f5b61f5a48a53c00f3b7174b9b9834c4b6e6');
  run('tar',['-xzf',archive]);
  const src=resolve('idric-linux-x86_64-'+rev,'compiler');
  mkdirSync(kit,{recursive:true});
  const [cc,...flags]=process.argv.slice(3);
  assert.equal(cc,resolve('_stage/bin/x86_64-w64-mingw32-gcc'));
  const support=join(src,'support/c');
  const header=join(support,'idris_net.h');
  writeFileSync(header,readFileSync(header,'utf8').replace('<Ws2tcpip.h>','<ws2tcpip.h>'));
  const sources=readdirSync(support).filter(f=>f.endsWith('.c')).concat(['windows/win_utils.c','windows/win_hack.c']);
  const dll=join(kit,'libidris2_support.dll');
  run(cc,[...flags,'-O2','-DWIN32_LEAN_AND_MEAN','-shared','-o',dll,...sources,'-lws2_32'],{cwd:support});
  assert.match(run('x86_64-w64-mingw32-objdump',['-f',dll]),/pei-x86-64/);
  const program=readFileSync(join(src,'build/exec/idris2_app/idris2.ss'),'utf8');
  const match='(load-shared-object "libidris2_support.so")';assert.equal(program.split(match).length,2);
  writeFileSync(join(kit,'idris2.ss'),program.replace(match,'(load-shared-object "libidris2_support.dll")'));
  for(const lib of paths)cpSync(join(src,'libs',lib,'build/ttc'),join(kit,'libs',lib),{recursive:true});
  for(const dir of ['js','chez'])cpSync(join(src,'support',dir),join(kit,'support',dir),{recursive:true});
  for(const file of [...sources,...readdirSync(support).filter(f=>f.endsWith('.h')),'windows/win_utils.h'])cpSync(join(support,file),join(kit,'support/c',file));
  writeFileSync(join(kit,'revision.json'),JSON.stringify({rev,archive:hash(archive),dll:hash(dll),sources},null,2)+'\n');
  writeFileSync(join(kit,'idric.cmd'),[
    '@echo off','setlocal DisableDelayedExpansion',
    'set "PATH=%~dp0;%~dp0..\\node;%PATH%"',
    'set "IDRIS2_PREFIX=%~dp0."','set "IDRIS2_CG=node"',
    'set "IDRIS2_PATH='+paths.map(l=>'%~dp0libs\\'+l).join(';')+'"',
    'set "IDRIS2_DATA=%~dp0support"','set "IDRIS2_LIBS=%~dp0"',
    'set "SCHEMEHEAPDIRS=%~dp0chez"',
    '"%~dp0chez\\scheme.exe" --program "%~dp0idris2.so" %*',
    'exit /b %errorlevel%',''].join('\r\n'));
}else{
  const setup=resolve('ChezScheme10.4.1.exe');
  run('curl.exe',['-fsSL','--retry','3','https://github.com/cisco/ChezScheme/releases/download/v10.4.1/ChezScheme10.4.1.exe','-o',setup]);
  assert.equal(hash(setup),'81c869b0f6a88dfeb37cc3c55198f816b7d08e5740900fef5e985f089476081d');
  run(setup,['/quiet','/norestart']);
  const roots=[process.env.ProgramFiles,process.env['ProgramFiles(x86)']].flatMap(p=>readdirSync(p).filter(f=>/^chez/i.test(f)).map(f=>join(p,f)));
  const files=roots.flatMap(dir=>readdirSync(dir,{recursive:true}).map(f=>join(dir,f)));
  const exe=files.find(f=>/[\\/]ta6nt[\\/]scheme\.exe$/i.test(f))||files.find(f=>/[\\/]a6nt[\\/]scheme\.exe$/i.test(f));
  console.log(roots,files.filter(f=>/\.boot$|scheme\.exe|license/i.test(f)).slice(0,24));assert.ok(exe);
  const abi=basename(dirname(exe));
  for(const p of files.filter(f=>f.includes('\\'+abi+'\\')&&/\.boot$|\.dll$|scheme\.exe$/i.test(f)))cpSync(p,join(kit,'chez',basename(p)));
  for(const p of files.filter(f=>/^(license|notice)(\.txt|\.md)?$/i.test(basename(f))))cpSync(p,join(kit,'chez',basename(p)));
  const cwd=resolve('smoke');mkdirSync(cwd,{recursive:true});
  const cmd=join(kit,'idric.cmd');
  const chez=join(kit,'chez');
  writeFileSync(join(kit,'compile.ss'),'(parameterize ([optimize-level 2] [compile-file-message #f]) (compile-program "idris2.ss" "idris2.so"))\n');
  run(join(chez,'scheme.exe'),['--script','compile.ss'],{cwd:kit,env:{...process.env,SCHEMEHEAPDIRS:chez,PATH:kit+';'+process.env.PATH}});
  assert.ok(existsSync(join(kit,'idris2.so')));
  const version=run('cmd.exe',['/d','/c',cmd,'--version'],{cwd});console.log(version);
  assert.match(version,/\d+\.\d+/);
  const program='module Main\n\nmain : IO ()\nmain = printLn ((6 * 7) : Integer)\n'.replace('((6 * 7) : Integer)','(the Integer (6 * 7))');
  writeFileSync(join(cwd,'Main.idric'),program);
  const msg=run('cmd.exe',['/d','/c',cmd,'--cg','node','Main.idric','-o','answer'],{cwd});console.log(msg.slice(-450));
  const result=run('node',['build/exec/answer'],{cwd}).trim();assert.equal(result,'42');
  cpSync(join(cwd,'Main.idric'),join(kit,'Main.idric'));
  writeFileSync(join(kit,'windows.json'),JSON.stringify({version,abi,program,result,chez:hash(setup),node:process.version},null,2)+'\n');
}
