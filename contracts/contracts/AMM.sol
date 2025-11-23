// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/metatx/ERC2771Context.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "./BinaryMarket.sol";

contract AMM is ReentrancyGuard, ERC2771Context {
    using SafeERC20 for IERC20;

    BinaryMarket public market;
    IERC20 public collateralToken;
    address public treasury;

    uint256 public reserveYes;
    uint256 public reserveNo;
    uint256 public totalLiquidity;
    mapping(address => uint256) public liquidity;

    event LiquidityAdded(address indexed provider, uint256 amount);
    event LiquidityRemoved(address indexed provider, uint256 amount);
    event Swap(
        address indexed user,
        bool isBuyYes,
        uint256 amountIn,
        uint256 amountOut
    );

    constructor(
        address _market,
        address _collateralToken,
        address _trustedForwarder,
        address _treasury
    ) ERC2771Context(_trustedForwarder) {
        market = BinaryMarket(_market);
        collateralToken = IERC20(_collateralToken);
        treasury = _treasury;
    }

    // Add liquidity: User provides Collateral.
    // AMM mints YES+NO. Keeps them in reserves.
    // Mints LP tokens to user.
    function addLiquidity(uint256 amount) external nonReentrant {
        require(amount > 0, "Amount must be > 0");

        collateralToken.safeTransferFrom(_msgSender(), address(this), amount);
        collateralToken.approve(address(market), amount);
        market.mint(amount); // AMM now has 'amount' YES and 'amount' NO shares.

        // Update reserves
        reserveYes += amount;
        reserveNo += amount;

        // Mint LP tokens
        // Initial liquidity or proportional
        uint256 lpAmount = amount;
        if (totalLiquidity > 0) {
            // If reserves have shifted, we might have a problem with 1:1 add.
            // For MVP, we assume adding liquidity always adds equal YES/NO (neutral).
            // But if reserves are unbalanced, adding equal YES/NO changes the price.
            // Standard CPMM requires adding proportional to current reserves.
            // But prediction markets usually allow adding neutral liquidity which shifts price back to 0.5?
            // Or we force adding proportional.
            // Let's force adding proportional if we want to preserve price.
            // But Market.mint gives equal YES/NO.
            // So we can only add equal YES/NO.
            // This means LPs always push price towards 0.5. This is acceptable for MVP.
            lpAmount = (amount * totalLiquidity) / reserveYes; // Simplified
        }

        liquidity[_msgSender()] += lpAmount;
        totalLiquidity += lpAmount;

        emit LiquidityAdded(_msgSender(), amount);
    }

    // Buy YES: User sends Collateral.
    // Effectively: User swaps Collateral for YES.
    // Implementation:
    // 1. User sends Collateral to AMM.
    // 2. AMM mints YES+NO (using that Collateral).
    // 3. AMM keeps NO (increasing reserveNo).
    // 4. AMM gives YES to user.
    // 5. PLUS, AMM swaps the new NO for more YES from the pool?
    // Actually, "Buy YES" usually means "Swap Collateral for YES".
    // In Gnosis: Buy YES = Sell Collateral for YES? No, Collateral is the numeraire.
    // Let's stick to: Swap YES for NO, or NO for YES.
    // If I have Collateral, I mint YES+NO. I have YES and NO.
    // I want only YES. So I sell my NO to the pool for YES.
    // Result: I have lots of YES, pool has more NO.

    function buyYes(
        uint256 investmentAmount
    ) external nonReentrant returns (uint256 yesOut) {
        collateralToken.safeTransferFrom(
            _msgSender(),
            address(this),
            investmentAmount
        );

        uint256 fee = (investmentAmount * 3) / 1000; // 0.3% fee
        uint256 amountToInvest = investmentAmount - fee;

        if (fee > 0) {
            collateralToken.safeTransfer(treasury, fee);
        }

        collateralToken.approve(address(market), amountToInvest);
        market.mint(amountToInvest);

        // Now AMM has amountToInvest of YES and NO.
        // It keeps the NO.
        reserveNo += amountToInvest;

        // It gives the minted YES to user.
        uint256 baseYes = amountToInvest;

        // Swap NO -> YES
        // We are effectively selling 'amountToInvest' of NO to the pool.

        // No fee on swap itself, fee already taken?
        // Or should we take fee on swap too? Usually one fee.
        // We took 0.3% upfront.
        // Standard CPMM swap fee is usually on the input amount of the swap.
        // Here the input to the swap is the NO shares.
        // If we want total 1% fee (0.3% platform, 0.7% LP), we should take 0.7% from the swap input.

        // Let's implement 0.7% LP fee on the swap.
        // Input amount = amountToInvest (NO shares).
        // amountInWithFee = amountToInvest * 993? No, 0.7% fee means 99.3% remains?
        // 0.7% = 7/1000.
        // amountInWithFee = amountToInvest * 993 / 1000.

        uint256 amountInWithLPFee = amountToInvest * 993;
        uint256 numeratorLP = amountInWithLPFee * reserveYes;
        uint256 denominatorLP = (reserveNo * 1000) + amountInWithLPFee;
        uint256 yesBought = numeratorLP / denominatorLP;

        reserveYes -= yesBought;
        // The minted YES/NO are transient.
        // Let's trace assets:
        // AMM mints X YES, X NO.
        // AMM gives X YES to User.
        // AMM puts X NO into Pool.
        // Pool gives Y YES to User (in exchange for X NO).
        // Pool loses Y YES.
        // So Pool Reserve Changes:
        // reserveNo += X
        // reserveYes -= Y

        yesOut = baseYes + yesBought;

        // Transfer YES to user
        // We need to transfer baseYes (which is in AMM from mint) + yesBought (from reserves)
        // AMM holds both baseYes and yesBought (since yesBought was in reserves, which AMM holds).
        // So we just transfer total to user.

        market.transferShares(address(this), _msgSender(), yesOut, 0);

        emit Swap(_msgSender(), true, investmentAmount, yesOut);
    }

    function buyNo(
        uint256 investmentAmount
    ) external nonReentrant returns (uint256 noOut) {
        collateralToken.safeTransferFrom(
            _msgSender(),
            address(this),
            investmentAmount
        );

        uint256 fee = (investmentAmount * 3) / 1000; // 0.3% fee
        uint256 amountToInvest = investmentAmount - fee;

        if (fee > 0) {
            collateralToken.safeTransfer(treasury, fee);
        }

        collateralToken.approve(address(market), amountToInvest);
        market.mint(amountToInvest);

        reserveYes += amountToInvest;

        uint256 baseNo = amountToInvest;

        // Swap YES -> NO
        uint256 amountInWithLPFee = amountToInvest * 993;
        uint256 numeratorLP = amountInWithLPFee * reserveNo;
        uint256 denominatorLP = (reserveYes * 1000) + amountInWithLPFee;
        uint256 noBought = numeratorLP / denominatorLP;

        reserveYes += amountToInvest;
        reserveNo -= noBought;

        noOut = baseNo + noBought;

        market.transferShares(address(this), _msgSender(), 0, noOut);

        emit Swap(_msgSender(), false, investmentAmount, noOut);
    }
}
