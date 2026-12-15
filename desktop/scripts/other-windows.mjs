/* The Windows installers for the processors that are not the usual one: 32-bit, and ARM.
 *
 *   npm run dist && npm run dist:other-windows
 *
 * Asked for together, electron-builder packs every processor's copy into one installer three times the size. Asked for
 * one at a time it gives them all the same name, each overwriting the last. Hence one at a time, with names. The ordinary
 * 64-bit installer keeps the plain name it has always had, because links to it are out in the world.
 */

import { Arch, Platform, build } from 'electron-builder';

for (const arch of ['ia32', 'arm64']) {
    await build({
        targets: Platform.WINDOWS.createTarget('nsis', Arch[arch]),
        publish: 'never',
        config: { nsis: { artifactName: '${productName} Setup ${version}-' + (arch === 'ia32' ? '32bit' : 'arm64') + '.${ext}' } },
    });
}
