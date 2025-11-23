import { ethers } from "hardhat";

async function main() {
    const [deployer] = await ethers.getSigners();

    console.log("Deploying contracts with the account:", deployer.address);

    // Deploy Treasury
    const Treasury = await ethers.getContractFactory("Treasury");
    const treasury = await Treasury.deploy();
    await treasury.waitForDeployment();
    console.log("Treasury deployed to:", await treasury.getAddress());

    // Deploy TrustedForwarder
    const TrustedForwarder = await ethers.getContractFactory("TrustedForwarder");
    const trustedForwarder = await TrustedForwarder.deploy();
    await trustedForwarder.waitForDeployment();
    console.log("TrustedForwarder deployed to:", await trustedForwarder.getAddress());

    // Deploy OracleAdapter
    const OracleAdapter = await ethers.getContractFactory("OracleAdapter");
    const oracleAdapter = await OracleAdapter.deploy();
    await oracleAdapter.waitForDeployment();
    console.log("OracleAdapter deployed to:", await oracleAdapter.getAddress());

    // Deploy BinaryMarket Implementation
    const BinaryMarket = await ethers.getContractFactory("BinaryMarket");
    const binaryMarket = await BinaryMarket.deploy(await trustedForwarder.getAddress());
    await binaryMarket.waitForDeployment();
    console.log("BinaryMarket Implementation deployed to:", await binaryMarket.getAddress());

    // Deploy MockToken
    const MockToken = await ethers.getContractFactory("MockToken");
    const mockToken = await MockToken.deploy();
    await mockToken.waitForDeployment();
    console.log("MockToken deployed to:", await mockToken.getAddress());

    // Deploy MarketFactory
    const MarketFactory = await ethers.getContractFactory("MarketFactory");
    const marketFactory = await MarketFactory.deploy(
        await binaryMarket.getAddress(),
        await trustedForwarder.getAddress(),
        await treasury.getAddress()
    );
    await marketFactory.waitForDeployment();
    console.log("MarketFactory deployed to:", await marketFactory.getAddress());

    // Deploy DisputeManager
    const DisputeManager = await ethers.getContractFactory("DisputeManager");
    const disputeManager = await DisputeManager.deploy(
        await mockToken.getAddress(),
        await trustedForwarder.getAddress()
    );
    await disputeManager.waitForDeployment();
    console.log("DisputeManager deployed to:", await disputeManager.getAddress());
}

// We will split this into two steps.
// 1. Create MockToken.sol
// 2. Update deploy.ts
main().catch((error) => {
    console.error(error);
    process.exitCode = 1;
});
