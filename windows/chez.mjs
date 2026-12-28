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
{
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
  const template=readFileSync(cmd,'utf8');
  const env={...process.env,SCHEMEHEAPDIRS:chez,PATH:kit+';'+process.env.PATH};
  const program='module Main\n\nmain : IO ()\nmain = printLn (the Integer (6 * 7))\n';
  writeFileSync(join(cwd,'Main.idric'),program);
  for(const level of [3,0,'source']){
    try{
      if(level!=='source'){
        writeFileSync(join(kit,'compile.ss'),'(parameterize ([optimize-level '+level+'] [compile-file-message #f]) (compile-program "idris2.ss" "idris2.so"))\n');
        run(join(chez,'scheme.exe'),['--script','compile.ss'],{cwd:kit,env});
        assert.ok(existsSync(join(kit,'idris2.so')));
      }
      writeFileSync(cmd,level==='source'?template.replace('idris2.so','idris2.ss'):template);
      const version=run('cmd.exe',['/d','/c',cmd,'--version'],{cwd});console.log(version);assert.match(version,/\d+\.\d+/);
      const msg=run('cmd.exe',['/d','/c',cmd,'--cg','node','Main.idric','-o','answer'+level],{cwd});console.log(msg.slice(-450));
      const result=run('node',['build/exec/answer'+level],{cwd}).trim();assert.equal(result,'42');
      cpSync(join(cwd,'Main.idric'),join(kit,'Main.idric'));
      writeFileSync(join(kit,'windows.json'),JSON.stringify({version,abi,level,program,result,chez:hash(setup),node:process.version},null,2)+'\n');
      console.log('WIN64 COMPILER',version,'level',level,'result',result);break;
    }catch(error){console.error('Compiler mode',level,String(error).slice(-920));}
  }
  assert.ok(existsSync(join(kit,'windows.json')),'No compiler mode passed a full compile and run');
}
