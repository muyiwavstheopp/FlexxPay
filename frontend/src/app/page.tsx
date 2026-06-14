"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import { useRouter } from "next/navigation";
import { useEffect } from "react";
import { useRole } from "@/hooks/useRole";

export default function Home() {
  const { role } = useRole();
  const router = useRouter();

  useEffect(() => {
    if (role === "admin") router.push("/admin");
    else if (role === "seller") router.push("/seller");
    else if (role === "buyer") router.push("/buyer");
  }, [role, router]);

  return (
    <main className="min-h-screen bg-gray-950 flex flex-col items-center justify-center gap-8">
      <div className="text-center">
        <h1 className="text-5xl font-bold text-white mb-3">FlexxPay</h1>
        <p className="text-gray-400 text-lg">
          Decentralised hire-purchase for phones and laptops
        </p>
      </div>
      <ConnectButton />
      <p className="text-gray-600 text-sm">
        Connect your wallet to get started
      </p>
    </main>
  );
}