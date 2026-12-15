'use strict';
const cp=require('node:child_process');
const path=require('node:path');
const windows=process.platform==='win32';
const probe=cp.spawnSync(windows?'where.exe':'which',['flutter'],{encoding:'utf8'});
if(probe.status!==0){console.error('BUILD BLOCKED: Flutter SDK is not installed or not on PATH. Android SDK and Java are also required.');process.exit(2);}
function run(command,args){
  const result=cp.spawnSync(command,args,{cwd:__dirname,stdio:'inherit',shell:windows && command==='flutter'});
  if(result.error)throw result.error;
  if(result.status!==0)process.exit(result.status||1);
}
run('flutter',['create','.','--project-name','chotlive','--org','vn.chotlive.app','--platforms=android','--no-pub']);
run(process.execPath,[path.join(__dirname,'configure-platforms.js')]);
run('flutter',['pub','get']);
run('flutter',['analyze','lib','test']);
run('flutter',['test']);
run('flutter',['build','apk','--release']);
