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
const [id,repository,branch,sha]=rows.find(x=>x[0]===name);
assert.match(sha,/^[a-f0-9]{40}$/);
assert.match(repository,/^[\w.-]+\/[\w.-]+$/);
mkdirSync(dest); mkdirSync(src);
const state={id,repository,branch,sha,runner:process.platform,os:release(),arch:process.arch,command_log:[],checks:[],outputs:{}};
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
async function gopeed(){
  process.env.CGO_ENABLED='0';
  process.env.GOOS='windows';process.env.GOARCH='amd64';
  run('go',['version']);
  const products=[['gopeed','gopeed'],['gopeed-api','api'],['gopeed-host','host'],['gopeed-updater','updater']];
  const failures=[];
  for(const [exe,dir] of products){
    try {
      const output=join(dest,exe+'.exe');
      run('go',['build','-tags','nosqlite','-trimpath','-ldflags=-s -w','-o',output,'./cmd/'+dir]);
      verifyPE(output);
      if(dir==='gopeed'){
        const buffer=Buffer.from('Cat Food windows x64 local transfer\n'.repeat(3000));
        const server=createServer((q,res)=>{
          const parts=/^bytes=(\d+)-(\d*)/.exec(q.headers.range||'');
          let start=parts?Number(parts[1]):0,end=parts&&parts[2]?Math.min(Number(parts[2]),buffer.length-1):buffer.length-1;
          if(parts){res.statusCode=206;res.setHeader('Content-Range','bytes '+start+'-'+end+'/'+buffer.length)}
          res.setHeader('Content-Length',end-start+1);res.setHeader('Accept-Ranges','bytes');res.end(buffer.subarray(start,end+1));
        });
        server.listen(0,'127.0.0.1');await once(server,'listening');
        try{
          const child=spawn(output,['-C','1','-D',src,'http://127.0.0.1:'+server.address().port+'/fixture.txt'],{cwd:src,timeout:60000,stdio:'inherit'});
          assert.equal((await once(child,'exit'))[0],0);
          assert.equal(hash(readFileSync(join(src,'fixture.txt'))),hash(buffer));
          state.checks.push('loopback download byte match');
        }finally{server.closeAllConnections();server.close()}
      }
      if(dir==='api'){
        const child=spawn(output,[],{cwd:src,timeout:40000,stdio:'inherit'});
        try{
          let ok=false;
          for(let i=0;i<20&&!ok;i++){
            await new Promise(r=>setTimeout(r,500));
            if(child.exitCode!==null)break;
            const value=await fetch('http://127.0.0.1:9999/api/v1/info',{signal:AbortSignal.timeout(3000)}).then(r=>r.json()).catch(()=>null);
            ok=value?.code===0;
          }
          assert(ok);state.checks.push('local API /api/v1/info returned code 0');
        }finally{child.kill()}
      }
    }catch(e){console.error(e);failures.push(exe)}
  }
  assert.deepEqual(failures,[]);
}
async function build(){
  assert.equal(process.platform,'win32'); assert.equal(process.arch,'x64');
  git('init','-q');git('config','core.autocrlf','false');git('config','core.longpaths','true');
  git('remote','add','origin','https://github.com/'+repository+'.git');
  git('fetch',...(name==='internetarchive'?['--tags']:['--no-tags','--depth=1']),'origin',sha);
  git('checkout','--detach',sha);assert.equal(git('rev-parse','HEAD'),sha);
  state.checks.push('source verified');
  for(const file of readdirSync(src).filter(n=>/^(license|copying)([-.].+)?$/i.test(n)))copy(file);
  switch(name){
    case 'gopeed': await gopeed();break;
    case 'kleinian-groups':{
      run('cargo',['--version']);
      run('cargo',['build','--release','-p','kleinian-cli','--target','x86_64-pc-windows-msvc']);
      copy('target/x86_64-pc-windows-msvc/release/kleinian-cli.exe');copy('Cargo.lock');
      const exe=join(dest,'kleinian-cli.exe'),png=join(dest,'example.png');
      verifyPE(exe);run(exe,['160','160','2','0','2','0','8',png]);
      const b=readFileSync(png);
      assert.equal(b.subarray(0,8).toString('hex'),'89504e470d0a1a0a');
      assert.equal(b.readUInt32BE(16),160);assert.equal(b.readUInt32BE(20),160);
      state.checks.push('rendered 160x160 PNG');break;
    }
    case 'ithon':{
      for(const p of ['README.md','ithon_host.py','Lib/ithon_frontend.py','Lib/ithon_static.py','Lib/ithon_run.py'])copy(p,p);
      cpSync(resolve('windows/ithon'),dest,{recursive:true});
      for(const line of readFileSync(join(dest,'sources.tsv'),'utf8').trim().split(/\r?\n/).slice(1)){
        const [file,,digest]=line.split('\t');assert.equal(hash(readFileSync(join(dest,file))),digest);
      }
      const cmd=['/d','/c','ithon.cmd'];
      const good=run('cmd.exe',[...cmd,'examples\\optiplex.pi'],{cwd:dest,encoding:'utf8'});
      assert.equal(good.trim(),'24');
      const bad=spawnSync('cmd.exe',[...cmd,'examples\\type-error.pi'],{cwd:dest,encoding:'utf8'});
      assert.ok(bad.status>0 && !bad.stdout.includes('should never execute') && /int|type/i.test(bad.stderr));
      state.checks.push('Ithon printed 24 and rejected wrong type before execution');break;
    }
    case 'manimi':
    case 'internetarchive':{
      run('python',['--version']);run('python',['-m','pip','wheel','--no-deps','-w',dest,'.']);
      const wheel=readdirSync(dest).find(n=>n.endsWith('.whl'));assert.ok(wheel);
      run('python',['-m','zipfile','-t',join(dest,wheel)]);state.checks.push('wheel integrity');
      if(name==='internetarchive'){
        run('python',['-m','venv','_test']);
        run(join(src,'_test/Scripts/python.exe'),['-m','pip','install',join(dest,wheel)]);
        run(join(src,'_test/Scripts/ia.exe'),['--version']);state.checks.push('ia --version');
      }break;
    }
    case 'Cayley':{
      npm('test');state.checks.push('three Node test suites');
      run('git',['archive','--format=zip','--output='+join(dest,'Cayley.zip'),sha]);break;
    }
    case 'Conway':{
      run('node',['--test','pattern-language/tests/pattern.test.mjs','hyperbolic237/tests/triangle237.test.mjs']);
      run('node',['pattern-language/pattern.mjs','pattern-language/examples/conway-442.pattern',join(dest,'conway-442.svg')]);
      run('node',['hyperbolic237/render.mjs','svg',join(dest,'klein-237.svg')]);
      for(const s of ['conway-442.svg','klein-237.svg'])assert.match(readFileSync(join(dest,s),'utf8'),/<svg\b/);
      copy('pattern-language');copy('hyperbolic237');state.checks.push('two Node suites and SVGs');break;
    }
    case 'L':{
      copy('index.html');copy('src');
      for(const file of ['app','forms','wegert'])run('node',['--check','src/'+file+'.js']);
      state.checks.push('browser sources staged and parsed');break;
    }
    case 'bookreader':
    case 'theta':{
      if(name==='bookreader')process.env.npm_config_script_shell=join(process.env.ProgramFiles,'Git','bin','sh.exe');
      npm('ci','--no-fund','--no-audit');npm('run',name==='theta'?'bundle':'build');
      if(name==='theta'){copy('android/app/src/main/assets/bakeoff.js');state.checks.push('browser asset only')}
      else {copy('BookReader');assert.ok(existsSync(join(dest,'BookReader/BookReader.css')));state.checks.push('web distribution built')}
      break;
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
