import { defineConfig } from 'vite';
import vue from '@vitejs/plugin-vue';
import path from 'node:path';

function fivemIifeHtmlPlugin() {
    return {
        name: 'fivem-iife-html',
        transformIndexHtml(html) {
            return html
                .replace(/<script type="module" crossorigin src="([^"]+)"><\/script>/g, '<script defer src="$1"></script>')
                .replace(/<link rel="stylesheet" crossorigin href="([^"]+)">/g, '<link rel="stylesheet" href="$1">');
        },
    };
}

export default defineConfig({
    plugins: [vue(), fivemIifeHtmlPlugin()],
    base: './',
    build: {
        outDir: path.resolve(__dirname, '../html'),
        emptyOutDir: true,
        assetsDir: '',
        cssCodeSplit: false,
        rollupOptions: {
            output: {
                format: 'iife',
                entryFileNames: 'dj.js',
                chunkFileNames: 'dj-[name].js',
                assetFileNames: (assetInfo) => {
                    if (assetInfo.name && assetInfo.name.endsWith('.css')) {
                        return 'dj.css';
                    }
                    return '[name][extname]';
                },
            },
        },
    },
});
