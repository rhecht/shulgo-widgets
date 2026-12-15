/* The only road between the panel and the main process.
 *
 * The renderer gets a handful of named calls and a state subscription — no Node, no file system, and
 * never the API key. Everything it draws arrives already worked out by shulgo-core in the main process.
 */

const { contextBridge, ipcRenderer } = require('electron');

contextBridge.exposeInMainWorld('shulgo', {
    getState: () => ipcRenderer.invoke('shulgo:getState'),
    onState: (callback) => {
        const listener = (_event, state) => callback(state);
        ipcRenderer.on('shulgo:state', listener);

        return () => ipcRenderer.removeListener('shulgo:state', listener);
    },

    refresh: () => ipcRenderer.invoke('shulgo:refresh'),
    // Y-M-D for that day's minyanim, or null for what's next from now.
    pickDay: (date) => ipcRenderer.invoke('shulgo:pickDay', date),
    onFind: (callback) => ipcRenderer.on('shulgo:find', (_event, which) => callback(which)),
    set: (changes) => ipcRenderer.invoke('shulgo:set', changes),
    openExternal: (url) => ipcRenderer.invoke('shulgo:openExternal', url),
    openSettings: () => ipcRenderer.invoke('shulgo:openSettings'),
    hidePanel: () => ipcRenderer.invoke('shulgo:hidePanel'),
    quit: () => ipcRenderer.invoke('shulgo:quit'),
    reportNetwork: (online) => ipcRenderer.invoke('shulgo:network', online),

    searchPlaces: (text) => ipcRenderer.invoke('shulgo:searchPlaces', text),
    // Asks; the main process does the confirming and the deleting.
    removeEverything: () => ipcRenderer.invoke('shulgo:removeEverything'),
    setPlace: (match) => ipcRenderer.invoke('shulgo:setPlace', match),
    settleTimezone: () => ipcRenderer.invoke('shulgo:settleTimezone'),
    setKey: (key, options) => ipcRenderer.invoke('shulgo:setKey', key, options),
    // Linking: the renderer gets the short code and how it is going, never the device code or the key.
    linkStart: () => ipcRenderer.invoke('shulgo:linkStart'),
    linkPoll: () => ipcRenderer.invoke('shulgo:linkPoll'),
    linkStop: () => ipcRenderer.invoke('shulgo:linkStop'),
});
