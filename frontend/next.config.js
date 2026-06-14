/** @type {import('next').NextConfig} */
const nextConfig = {
  webpack: (config, { isServer }) => {
    if (!isServer) {
      config.resolve.fallback = {
        ...config.resolve.fallback,
        fs: false,
        net: false,
        tls: false,
        encoding: false,
        "pino-pretty": false,
      };
    }
    return config;
  },
  experimental: {
    serverComponentsExternalPackages: [
      "@rainbow-me/rainbowkit",
      "wagmi",
      "viem",
    ],
  },
};

module.exports = nextConfig;