/** @type {import('next').NextConfig} */
const nextConfig = {
  async rewrites() {
    return [
      // Apple requires this exact unauthenticated path with no extension.
      // Served via an API route instead of a literal `.well-known/` folder
      // to avoid dotfile-handling quirks in the App Router / on Vercel.
      {
        source: "/.well-known/apple-app-site-association",
        destination: "/api/aasa",
      },
    ];
  },
};

module.exports = nextConfig;
