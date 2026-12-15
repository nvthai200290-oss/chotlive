const test=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const os=require('node:os');
const path=require('node:path');
const cp=require('node:child_process');
const source=path.join(__dirname,'../chotlive-app');

for(const kotlinDsl of [true,false])test(`Android config applies idempotently, Kotlin DSL=${kotlinDsl}`,()=>{
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'chotlive-config-'));
  try{
    fs.cpSync(path.join(source,'platform-overrides'),path.join(dir,'platform-overrides'),{recursive:true});
    fs.copyFileSync(path.join(source,'configure-platforms.js'),path.join(dir,'configure-platforms.js'));
    const base=path.join(dir,'android/app/src/main');
    fs.mkdirSync(path.join(base,'kotlin/vn/chotlive/app/chotlive'),{recursive:true});
    const activity=path.join(base,'kotlin/vn/chotlive/app/chotlive/MainActivity.kt');
    fs.writeFileSync(activity,'package vn.chotlive.app.chotlive\nclass MainActivity {}');
    const gradle=path.join(dir,'android/app',kotlinDsl?'build.gradle.kts':'build.gradle');
    fs.writeFileSync(gradle,kotlinDsl?'android { defaultConfig { minSdk = flutter.minSdkVersion } }':'android { defaultConfig { minSdkVersion flutter.minSdkVersion } }');
    for(let i=0;i<2;i++)cp.execFileSync(process.execPath,[path.join(dir,'configure-platforms.js')]);
    const manifest=fs.readFileSync(path.join(base,'AndroidManifest.xml'),'utf8');
    assert.match(manifest,/BLUETOOTH_SCAN[^>]*neverForLocation/);
    assert.match(manifest,/ACCESS_FINE_LOCATION[^>]*maxSdkVersion="30"/);
    assert.match(manifest,/android:exported="false" android:grantUriPermissions="true"/);
    assert.ok(!manifest.includes('MANAGE_EXTERNAL_STORAGE'));
    const native=fs.readFileSync(activity,'utf8');
    assert.match(native,/^package vn.chotlive.app.chotlive/);
    assert.ok(!native.includes('__PACKAGE__'));
    assert.equal((fs.readFileSync(gradle,'utf8').match(/androidx.core:core:1.13.1/g)||[]).length,1);
    assert.match(fs.readFileSync(gradle,'utf8'),kotlinDsl?/minSdk = maxOf\(23, flutter.minSdkVersion\)/:/minSdkVersion Math.max\(23, flutter.minSdkVersion\)/);
    const sharePaths=fs.readFileSync(path.join(base,'res/xml/printer_paths.xml'),'utf8');
    assert.match(sharePaths,/<cache-path[^>]*path="printer_share\/"/);
    assert.ok(!sharePaths.includes('root-path'));
  }finally{fs.rmSync(dir,{recursive:true,force:true});}
});
