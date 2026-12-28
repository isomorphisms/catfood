import {spawn,spawnSync,execFileSync} from 'node:child_process';
import {resolve,join,basename} from 'node:path';
import {cpSync,existsSync,readFileSync,readdirSync,statSync,mkdirSync,writeFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {release} from 'node:os';
import assert from 'node:assert/strict';

const root=process.cwd(), dest=resolve('_out'), src=resolve('_product'), name=process.argv[2];
const rows=readFileSync('windows/sources.tsv','utf8').trim().split(/\r?\n/).slice(1).map(l=>l.split('\t'));
const [id,repository,branch,sha]=rows.find(x=>x[0]===(['jq','miller','csvkit','node'].includes(name)?'ithon':name));
assert.match(sha,/^[a-f0-9]{40}$/);
assert.match(repository,/^[\w.-]+\/[\w.-]+$/);
mkdirSync(dest); mkdirSync(src);
const state={id:name,source:id===name?{repository,branch,sha}:null,runner:process.platform,os:release(),arch:process.arch,command_log:[],checks:[],outputs:{}};
const run=(cmd,args=[],opts={})=>{
  console.log('>',cmd,...args);
  state.command_log.push([cmd,...args]);
  return execFileSync(cmd,args,{cwd:src,stdio:opts.encoding?['ignore','pipe','pipe']:'inherit',timeout:1200000,...opts});
};
const git=(...args)=>run('git',args,{encoding:'utf8'}).trim();
const npm=(...args)=>run('cmd.exe',['/d','/c','npm.cmd',...args]);
const hash=b=>createHash('sha256').update(b).digest('hex');
const copy=(p,to=basename(p))=>cpSync(join(src,p),join(dest,to),{recursive:true});
const verifyPE=(file)=>{
  const bytes=readFileSync(file),off=bytes.readUInt32LE(60);
  assert.equal(bytes.readUInt16LE(0),0x5a4d);assert.equal(bytes.readUInt32LE(off),0x4550);
  assert.equal(bytes.readUInt16LE(off+4),0x8664);assert.equal(bytes.readUInt16LE(off+24),0x20b);
  assert.equal(bytes.readUInt16LE(off+22)&0x2000,0);
  state.checks.push(basename(file)+' PE32+ AMD64');
};
const python=(...args)=>run('py.exe',['-3.12','-X','utf8','-B',...args]);
const powershell=(...args)=>run('pwsh.exe',['-NoProfile','-Command',...args]);
const download=(url,file)=>run('curl.exe',['-fsSL','--retry','3',url,'-o',file]);
const verify=(p,manifest)=>{
  const digest=hash(readFileSync(join(src,p)));
  assert.ok(readFileSync(join(src,manifest),'utf8').split(/\r?\n/).some(l=>l.startsWith(digest)&&l.endsWith(' '+p)));
  state.checks.push('published SHA256 for '+p);
};
process.env.PYTHONUTF8='1';
async function build(){
  assert.equal(process.platform,'win32'); assert.equal(process.arch,'x64');
  if(state.source){
    git('init','-q');git('config','core.autocrlf','false');git('config','core.longpaths','true');
    git('remote','add','origin','https://github.com/'+repository+'.git');
    git('fetch','--no-tags','--depth=1','origin',sha);git('checkout','--detach',sha);assert.equal(git('rev-parse','HEAD'),sha);
    state.checks.push('source verified');
    for(const file of readdirSync(src).filter(n=>/^(license|copying)([-.].+)?$/i.test(n)))copy(file);
  }
  switch(name){
    case 'computer-science':{
      copy('signed-gaps');
      const runner=resolve('_ithon','ithon.cmd');
      const output=run('cmd.exe',['/d','/c',runner,'check_signed_gaps.pi'],{cwd:join(dest,'signed-gaps'),encoding:'utf8'});
      assert.match(output,/PASS signed gaps/);state.checks.push(output.trim());break;
    }
    case 'irk':{
      for(const p of ['irk.py','name_types.py','emit_r.py','read_source.py','requirements.txt','examples','tests','README.md','model'])copy(p);
      python('-m','pip','install','-r','requirements.txt','tokenizers==0.22.2');
      writeFileSync(join(dest,'windows-requirements.txt'),'-r requirements.txt\ntokenizers==0.22.2\n');
      python('irk.py','examples/downsize_image.irk','-o',join(dest,'downsize.R'));
      assert.match(readFileSync(join(dest,'downsize.R'),'utf8'),/downsize_image/);
      state.checks.push('compiled exact-name example to R');
      run(join(process.env.ProgramFiles,'Git','bin','sh.exe'),['model/fetch.sh']);
      copy('model');state.checks.push('verified pinned model weights and tokenizer');
      python('-m','unittest','discover','-s','tests');state.checks.push('unit tests');break;
    }
    case 'ir':{
      const dir='code/src/gnuwin32';
      assert.ok(existsSync(join(src,dir,'Makefile')));
      const prereqs=['make','gfortran','ick','texi2any','sh','perl'];
      const available=Object.fromEntries(prereqs.map(p=>[p,spawnSync('where.exe',[p],{encoding:'utf8'}).stdout.trim()]));
      writeFileSync(join(dest,'preflight.json'),JSON.stringify(available,null,2));
      run('make',['-n','-C',dir,'all','CC=ick']);
      assert.ok(available.ick&&available.gfortran,'Windows ICK and Fortran are both required to proceed');
      break;
    }
    case 'klein-quartic':{
      python('papercraft/build-joining-key.py','--check');copy('papercraft');
      state.checks.push('papercraft check');
      const orig=readFileSync(join(src,'kq.py'),'utf8');
      const py3=orig.replace('import random','import random, colorsys').replace('vtk.vtkMath.HSVToRGB(', 'colorsys.hsv_to_rgb(').replace(/^( *)print(?: (.+))?$/gm,(_,indent,s)=>indent+'print('+(s||'')+')');
      writeFileSync(join(dest,'kq.py'),py3);
      copy('math_functions.py');copy('kq.py','original-kq.py.txt');
      const pos=py3.indexOf('iren.Initialize()');assert.ok(pos>0);
      writeFileSync(join(src,'export_model.py'),py3.slice(0,pos));
      python('-m','pip','install','vtk==9.4.2');
      python('-m','py_compile',join(dest,'kq.py'));
      for(const p of ['kq.obj','kq_surface.obj','plane.obj'])if(existsSync(join(src,p)))run('cmd.exe',['/d','/c','del',p]);
      python('export_model.py');
      for(const p of ['kq.obj','kq_surface.obj','plane.obj','flat_inner.obj','flat_outer.obj']){
        const obj=readFileSync(join(src,p),'utf8');assert.match(obj,/^v /m);assert.match(obj,/^f /m);copy(p);
      }
      copy('export_model.py');state.checks.push('VTK built scene, wrote five OBJ files before GUI initialization');break;
    }
    case 'ithon':{
      const embed='python-3.12.10-embed-amd64.zip';
      download('https://www.python.org/ftp/python/3.12.10/'+embed,embed);
      python('-m','zipfile','-e',embed,'runtime');
      const exe=join(src,'runtime/python.exe');
      verifyPE(exe);
      powershell("if ((Get-AuthenticodeSignature .\\runtime\\python.exe).Status -ne 'Valid') {throw 'Unverified signature'}");
      assert.ok(existsSync(join(src,'runtime/LICENSE.txt')));
      cpSync(resolve('_ithon'),dest,{recursive:true});copy('runtime');
      writeFileSync(join(dest,'portable.cmd'),'@echo off\r\nsetlocal DisableDelayedExpansion\r\nset "ITHON_PYTHON=%~dp0runtime\\python.exe"\r\n"%~dp0ithon.cmd" %*\r\n');
      const good=run('cmd.exe',['/d','/c','portable.cmd','examples\\optiplex.pi'],{cwd:dest,encoding:'utf8'});
      assert.equal(good.trim(),'24');
      const bad=spawnSync('cmd.exe',['/d','/c','portable.cmd','examples\\type-error.pi'],{cwd:dest,encoding:'utf8'});
      assert.ok(bad.status>0&&/int|type/i.test(bad.stderr));
      state.checks.push('signed Python interpreter and positive and negative Ithon cases');break;
    }
    case 'jq':{
      const base='https://github.com/jqlang/jq/releases/download/jq-1.8.2/';
      download(base+'jq-windows-amd64.exe','jq-windows-amd64.exe');download(base+'sha256sum.txt','sha256sum.txt');
      verify('jq-windows-amd64.exe','sha256sum.txt');
      download('https://raw.githubusercontent.com/jqlang/jq/jq-1.8.2/COPYING','COPYING');copy('COPYING');
      copy('jq-windows-amd64.exe','jq.exe');verifyPE(join(dest,'jq.exe'));
      const val=run(join(dest,'jq.exe'),['-n','[2,3,4]|add'],{encoding:'utf8'});
      assert.equal(val.trim(),'9');state.checks.push('jq sum 9');break;
    }
    case 'miller':{
      process.env.GOBIN=dest;process.env.CGO_ENABLED='0';
      run('go',['install','github.com/johnkerl/miller/v6/cmd/mlr@v6.21.0']);
      verifyPE(join(dest,'mlr.exe'));
      run(join(dest,'mlr.exe'),['--version']);writeFileSync(join(src,'in.csv'),'x,y\n2,3\n');
      const out=run(join(dest,'mlr.exe'),['--csv','cut','-f','y','in.csv'],{encoding:'utf8'});
      assert.equal(out.trim().replaceAll('\r',''),'y\n3');
      download('https://raw.githubusercontent.com/johnkerl/miller/v6.21.0/LICENSE.txt','LICENSE.txt');copy('LICENSE.txt');
      state.checks.push('mlr projected column y from CSV');break;
    }
    case 'csvkit':{
      python('-m','pip','download','--only-binary=:all:','-d',dest,'csvkit==2.2.0');
      python('-m','venv','venv');
      run('venv/Scripts/python.exe',['-m','pip','install','--no-index','--find-links',dest,'csvkit==2.2.0']);
      writeFileSync(join(src,'in.csv'),'x,y\n2,3\n');
      const out=run('venv/Scripts/csvcut.exe',['-c','y','in.csv'],{encoding:'utf8'});
      assert.equal(out.trim().replaceAll('\r',''),'y\n3');state.checks.push('offline install and csvcut');break;
    }
    case 'yt-shorts':{
      const exe=join(dest,'image_draw_oracle.exe');
      run('go',['build','-trimpath','-ldflags=-s -w','-o',exe,'ci/testdata/image_draw_oracle.go']);verifyPE(exe);
      const input=resolve('_kleinian','example.png');
      run(exe,[input,input,'12','22',join(dest,'composite.png')]);
      const b=readFileSync(join(dest,'composite.png'));
      assert.equal(b.subarray(0,8).toString('hex'),'89504e470d0a1a0a');assert.equal(b.readUInt32BE(16),160);assert.equal(b.readUInt32BE(20),160);
      state.checks.push('PNG composition reference');break;
    }
    case 'node':{
      const release='v22.24.0', dir='node-'+release+'-win-x64',base='https://nodejs.org/dist/'+release+'/';
      download(base+dir+'.zip',dir+'.zip');download(base+'SHASUMS256.txt','sha.txt');verify(dir+'.zip','sha.txt');
      python('-m','zipfile','-e',dir+'.zip','node');
      copy('node/'+dir+'/node.exe');copy('node/'+dir+'/LICENSE');verifyPE(join(dest,'node.exe'));
      assert.equal(run(join(dest,'node.exe'),['-v'],{encoding:'utf8'}).trim(),release);state.checks.push('node '+release);break;
    }
    default:throw Error('unknown product');
  }
}
try{await build();state.result='COMPLETED'}
catch(e){state.result='FAILED';console.error(e);process.exitCode=1}
finally{
  for(const p of readdirSync(dest,{recursive:true})){
    const f=join(dest,p);if(statSync(f).isFile())state.outputs[p]=hash(readFileSync(f));
  }
  writeFileSync(join(dest,'build.json'),JSON.stringify(state,null,2)+'\n');
  console.log('EVIDENCE',name,state.result,state.checks,JSON.stringify(Object.fromEntries(Object.entries(state.outputs).filter(([n])=>/\.(exe|whl|cmd|svg|zip|png)$/.test(n)))).slice(0,1800));
}
