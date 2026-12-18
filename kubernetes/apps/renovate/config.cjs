const { readFileSync } = require('node:fs');

module.exports = {
  platform: 'github',
  token: readFileSync('/auth/token', 'utf8').trim(),
  onboarding: false,
  requireConfig: 'required',
  autodiscover: false,
  allowScripts: false,
  allowedCommands: [],
  binarySource: 'global',
  baseDir: '/tmp/renovate',
  cacheDir: '/tmp/cache',
};
