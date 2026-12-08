import { defineConfig } from 'vitepress'

export default defineConfig({
  title: 'Lute Proxy',
  description: 'Single-binary API proxy powered by Lute for secret injection, host whitelisting, and Luau middleware.',
  themeConfig: {
    nav: [
      { text: 'Home', link: '/' },
      { text: 'Getting Started', link: '/getting-started' }
    ],

    sidebar: [
      {
        text: 'Documentation',
        items: [
          { text: 'Getting Started', link: '/getting-started' },
          { text: 'Configuration', link: '/configuration' },
          { text: 'HTTP API & Errors', link: '/api' },
          { text: 'Middleware', link: '/middleware' },
          { text: 'Roblox Integration', link: '/roblox' },
          { text: 'Deployment & Troubleshooting', link: '/deployment' }
        ]
      }
    ],

    socialLinks: [
      { icon: 'github', link: 'https://github.com/0a-r4/lute-proxy' }
    ]
  }
})





