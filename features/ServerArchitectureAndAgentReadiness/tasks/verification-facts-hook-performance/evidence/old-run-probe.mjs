import assert from 'node:assert/strict';
import { spawn as nativeSpawn } from 'node:child_process';
import { once } from 'node:events';
import { tmpdir } from 'node:os';
let child;
const spawn=(...args)=>{child=nativeSpawn(...args);return child};
const workspace=tmpdir(), env={...process.env}, utf8=new TextDecoder('utf-8',{fatal:true});
const metrics={calls:{},peakCalls:0};let activeCalls=0;
function run(args, input = Buffer.alloc(0), kind = 'command') {
  const started = performance.now();
  metrics.peakCalls = Math.max(metrics.peakCalls, ++activeCalls);
  return new Promise((resolve, reject) => {
    const p = spawn('pwsh', args, { cwd: workspace, env, windowsHide: true, stdio: ['pipe', 'pipe', 'pipe'] });
    const stdout = [], stderr = [];
    const timer = setTimeout(() => { setTimeout(() => p.kill(), 100); reject(new Error('Hook process exceeded 25 seconds')); }, 30);
    p.on('error', e => { clearTimeout(timer); reject(e); });
    p.stdin.on('error', e => { clearTimeout(timer); setTimeout(() => p.kill(), 100); reject(e); });
    p.stdout.on('data', x => stdout.push(x)); p.stderr.on('data', x => stderr.push(x));
    p.on('close', code => {
      clearTimeout(timer);
      try { resolve({ code, stdout: utf8.decode(Buffer.concat(stdout)), stderr: utf8.decode(Buffer.concat(stderr)) }); }
      catch (e) { reject(new Error(args.join(' ') + ': ' + e.message)); }
    });
    p.stdin.end(input);
  }).finally(() => {
    activeCalls--;
    const value = metrics.calls[kind] ??= { count: 0, elapsedMs: 0 };
    value.count++; value.elapsedMs += performance.now() - started;
  });
}

try {
  await run(['-NoProfile','-Command','Start-Sleep 30']);
  throw new Error('Expected timeout');
} catch(error) {
  const beforeClose=child.exitCode===null && child.signalCode===null;
  assert.equal(beforeClose,true,'Original call unexpectedly waited for exit');
  await once(child,'close');
  console.log(JSON.stringify({source:'frozen original run function',injection:'30ms deadline; real kill delayed 100ms',returnedBeforeExit:beforeClose,originalError:error.message,independentCleanupConfirmed:true}));
}
