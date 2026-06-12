// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "forge-std/Script.sol";
import "../src/FlexxPay.sol";

contract DeployFlexxPay is Script {

    // -------------------------------------------------------------------------
    // SEPOLIA ADDRESSES
    // -------------------------------------------------------------------------

    // Circle's official USDC on Sepolia
    address constant SEPOLIA_USDC = 0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238;

    // -------------------------------------------------------------------------
    // RUN
    // -------------------------------------------------------------------------

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address platformWallet     = vm.envAddress("PLATFORM_WALLET");

        address deployer = vm.addr(deployerPrivateKey);

        console.log("==============================================");
        console.log("      FlexxPay Deployment - Sepolia           ");
        console.log("==============================================");
        console.log("Deployer        :", deployer);
        console.log("Platform wallet :", platformWallet);
        console.log("USDC address    :", SEPOLIA_USDC);
        console.log("----------------------------------------------");

        // -- pre-flight checks ------------------------------------------------
        require(platformWallet != address(0), "Deploy: PLATFORM_WALLET not set");
        require(platformWallet != deployer,   "Deploy: platform wallet should differ from deployer");

        vm.startBroadcast(deployerPrivateKey);

        FlexxPay flexxpay = new FlexxPay(SEPOLIA_USDC, platformWallet);

        vm.stopBroadcast();

        // -- post-deployment log ----------------------------------------------
        console.log("FlexxPay deployed :", address(flexxpay));
        console.log("Owner             :", flexxpay.owner());
        console.log("USDC              :", address(flexxpay.usdc()));
        console.log("Platform wallet   :", flexxpay.platformWallet());
        console.log("==============================================");
        console.log("Next steps:");
        console.log("  1. Verify contract on Etherscan (see PrintVerifyCommand)");
        console.log("  2. Copy deployed address into your backend .env");
        console.log("  3. Backend calls approveSeller() when vendors sign up");
        console.log("  4. Fund buyer wallets with Sepolia USDC for testing");
        console.log("==============================================");
    }
}

// -----------------------------------------------------------------------------
// VERIFICATION HELPER
// Prints the exact forge verify-contract command to run after deployment
// -----------------------------------------------------------------------------

contract PrintVerifyCommand is Script {

    function run() external view {
        address flexxpayAddress = vm.envAddress("FLEXXPAY_ADDRESS");
        address platformWallet  = vm.envAddress("PLATFORM_WALLET");

        console.log("==============================================");
        console.log("Run this command to verify on Etherscan:");
        console.log("==============================================");
        console.log(
        string(abi.encodePacked(
        "forge verify-contract ",
        vm.toString(flexxpayAddress),
        " src/FlexxPay.sol:FlexxPay",
        " --chain base-sepolia",
        " --etherscan-api-key $ETHERSCAN_API_KEY",
        " --constructor-args $(cast abi-encode \"constructor(address,address)\" ",
        vm.toString(address(0x036CbD53842c5426634e7929541eC2318f3dCF7e)),
        " ",
        vm.toString(platformWallet),
        ")"
    ))
);
        console.log("==============================================");
    }
}