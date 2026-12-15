/* Opens the desktop widget against the pretend ShulGo and takes its picture, with settings of its own so
 * that it never touches a ShulGo already installed on the machine.
 *
 *   node ../tools/pretend-shulgo.mjs &   npx electron scripts/look.mjs OUTPUT-DIR
 */

import { app, BrowserWindow } from 'electron';
import { mkdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';

const out = process.argv.at(-1);
const data = join(out, 'user-data');
mkdirSync(data, { recursive: true });
app.setPath('userData', data);
writeFileSync(join(data, 'settings.json'), JSON.stringify({
    apiBaseUrl: 'http://localhost:8099/api/v1', place: 'Lakewood, NJ', latitude: 40.0979, longitude: -74.2176,
    locationLabel: 'Lakewood, NJ', glass: 'solid', askedToInstall: true,
}));
process.env.SHULGO_API_KEY = `sg_live_${'0'.repeat(40)}`;
process.argv.push('--dev', '--show');

await import('../src/main/main.js');

const wait = (ms) => new Promise((r) => setTimeout(r, ms));
app.whenReady().then(async () => {
    await wait(2500);
    const panel = BrowserWindow.getAllWindows()[0];
    const errors = [];
    panel.webContents.on('console-message', (e) => errors.push(e.message));
    const js = (code) => panel.webContents.executeJavaScript(code);
    const press = (text) => js(`(() => { const b = [...document.querySelectorAll('button')].find((x) => x.textContent.trim() === ${JSON.stringify(text)}); b?.click(); return Boolean(b); })()`);
    const shot = async (name) => writeFileSync(join(out, `${name}.png`), (await panel.webContents.capturePage()).toPNG());

    await shot('1-now');
    console.log('tomorrow', await press('Tomorrow')); await wait(700); await shot('2-tomorrow');
    console.log('mincha', await press('Mincha')); await wait(700); await shot('3-tomorrow-mincha');
    console.log('pick', await press('Pick a day')); await wait(300); await shot('4-calendar');
    console.log('next month', await press('›')); await wait(300); await shot('5-next-month');
    const day = await js(`(() => { const b = [...document.querySelectorAll('.calendar-grid button:enabled')][4]; b.click(); return b.getAttribute('aria-label'); })()`);
    console.log('picked', day); await wait(700); await shot('6-picked');
    console.log('all', await press('All')); await wait(700); await shot('7-picked-all');
    console.log('now', await press('From now')); await wait(500); await shot('8-back');
    // The place box.
    await js(`document.getElementById('where').click(); const i = document.getElementById('search-input'); i.value = 'Monsey'; i.dispatchEvent(new Event('input'));`);
    await wait(900); await shot('9-place');
    console.log('places found', await js(`document.querySelectorAll('.search-hit').length`));
    console.log('errors', JSON.stringify(errors));
    app.exit(0);
});
