const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const interval = 3000;

function fingerprint(file) {
  const info = fs.lstatSync(file, { bigint: true });
  if (!info.isFile()) throw new Error('播放器缓存应为普通文件。');
  return `${file}:${info.ino}:${info.size}:${info.mtimeNs}:${info.ctimeNs}`;
}

function reconcile(findTarget, apply, report) {
  let observed;
  let checked;
  return () => {
    let target;
    let current;
    try {
      target = findTarget();
      current = fingerprint(target);
    } catch (error) {
      observed = checked = undefined;
      const reason = /^(?:未找到|找到多个|发现多个|播放器缓存应为)[^：\r\n]*/.exec(error.message)?.[0];
      report(reason || '暂时无法读取播放页或播放器缓存。');
      return;
    }
    if (current !== observed) {
      observed = current;
      return;
    }
    if (current === checked) return;
    let result;
    try {
      result = apply(target);
      checked = result === '已是所需状态' ? current : undefined;
    } catch (error) {
      // A cache written concurrently is checked again after it settles.
      const retry = ['ENOENT', 'EBUSY', 'EPERM', 'EACCES'].includes(error.code) || error.message === '操作期间文件发生变化。';
      checked = retry ? undefined : current;
      result = /^(?:无法唯一识别|无法确认|检测到)[^：\r\n]*/.exec(error.message)?.[0]
        || '未能应用，请运行手动补丁的 status 排查。';
    }
    report(`播放器缓存 ${path.basename(target)}：${result}`);
  };
}

function watch() {
  const mac = process.platform === 'darwin';
  if (!mac && process.platform !== 'win32') throw new Error('仅支持 Windows 和 macOS。');
  const patcher = mac ? require('../mac/scripts/youku-patch-mac.cjs') : require('../youku-4k-repair/scripts/youku-patch.cjs');
  const appSupport = mac ? path.join(os.homedir(), 'Library', 'Application Support') : process.env.LOCALAPPDATA;
  if (!appSupport || !path.isAbsolute(appSupport)) throw new Error('未找到用户数据目录。');
  const directory = path.join(appSupport, 'youku-4k-repair');
  fs.mkdirSync(directory, { recursive: true });
  let lastMessage;
  function report(message) {
    if (message === lastMessage) return;
    fs.writeFileSync(path.join(directory, 'auto-status.txt'), `${new Date().toISOString()} ${message}\n`, 'utf8');
    lastMessage = message;
  }
  let macProfile;
  const tick = reconcile(
    () => {
      if (!mac) return patcher.playerTarget();
      try {
        return patcher.playerTarget(macProfile ??= patcher.appDataDir());
      } catch (error) {
        macProfile = undefined;
        throw error;
      }
    },
    target => patcher.change(patcher.player, target, false, false),
    report,
  );
  report('正在检查播放器缓存。');
  tick();
  setInterval(tick, interval);
}

if (require.main === module) watch();
module.exports = { reconcile };
