'use strict';
const fs = require('node:fs');
const path = require('node:path');
const base = path.join(__dirname, 'android/app/src/main');
if (!fs.existsSync(base)) throw Error('Run flutter create --platforms=android --no-pub . first');
function files(dir) {
  return fs.readdirSync(dir, {withFileTypes:true}).flatMap(e =>
    e.isDirectory() ? files(path.join(dir,e.name)) : [path.join(dir,e.name)]);
}
const activity = files(path.join(base,'kotlin')).find(p => p.endsWith('MainActivity.kt'));
if (!activity) throw Error('Generated Kotlin MainActivity.kt was not found');
const pkg = fs.readFileSync(activity,'utf8').match(/^package\s+([\w.]+)/m)?.[1];
if (!pkg) throw Error('Cannot determine generated Android package');
const overrides = path.join(__dirname,'platform-overrides');
fs.writeFileSync(activity,fs.readFileSync(path.join(overrides,'MainActivity.kt'),'utf8').replace('__PACKAGE__',pkg));
fs.copyFileSync(path.join(overrides,'AndroidManifest.xml'),path.join(base,'AndroidManifest.xml'));
fs.mkdirSync(path.join(base,'res/xml'),{recursive:true});
fs.copyFileSync(path.join(overrides,'printer_paths.xml'),path.join(base,'res/xml/printer_paths.xml'));
const gradle = ['build.gradle.kts','build.gradle'].map(p => path.join(__dirname,'android/app',p)).find(fs.existsSync);
if (!gradle) throw Error('Missing app Gradle config');
let text = fs.readFileSync(gradle,'utf8');
text = text.replace(/minSdk\s*=\s*flutter.minSdkVersion/g,'minSdk = maxOf(23, flutter.minSdkVersion)')
  .replace(/minSdkVersion\s+flutter.minSdkVersion/g,'minSdkVersion Math.max(23, flutter.minSdkVersion)');
if (!text.includes('androidx.core:core:1.13.1')) text += '\ndependencies {\n    implementation("androidx.core:core:1.13.1")\n}\n';
fs.writeFileSync(gradle,text);
const counterTest = path.join(__dirname,'test/widget_test.dart');
if (fs.existsSync(counterTest) && fs.readFileSync(counterTest,'utf8').includes('Counter increments smoke test')) fs.unlinkSync(counterTest);
console.log('Configured Android discovery, permissions, image sharing and the Flutter-compatible minimum SDK.');
