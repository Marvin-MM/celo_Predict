// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts-upgradeable/proxy/utils/Initializable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/metatx/ERC2771ContextUpgradeable.sol";
import "@openzeppelin/contracts-upgradeable/utils/ContextUpgradeable.sol";

interface IOracleAdapter {
    function requestResolution(bytes32 questionId) external;
}

contract BinaryMarket is
    Initializable,
    ReentrancyGuardUpgradeable,
    ERC2771ContextUpgradeable
{
    using SafeERC20 for IERC20;

    enum MarketStatus {
        Open,
        Resolved,
        Disputed
    }

    struct MarketInfo {
        string question;
        string metadataCid;
        uint256 closeTimestamp;
        IERC20 collateralToken;
        address oracleAdapter;
        bytes32 questionId;
        MarketStatus status;
        bool outcome; // true = YES, false = NO
        uint256 totalYesShares;
        uint256 totalNoShares;
        uint256 disputeWindowEnd;
        address disputeManager;
    }

    MarketInfo public marketInfo;
    address public factory;

    // Mapping of user address to shares
    mapping(address => uint256) public yesShares;
    mapping(address => uint256) public noShares;

    event MarketResolved(bool outcome);
    event SharesPurchased(
        address indexed buyer,
        bool isYes,
        uint256 amount,
        uint256 cost
    );
    event PayoutClaimed(address indexed user, uint256 amount);

    modifier onlyFactory() {
        require(msg.sender == factory, "Only factory");
        _;
    }

    modifier onlyOracle() {
        require(msg.sender == marketInfo.oracleAdapter, "Only oracle");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor(
        address _trustedForwarder
    ) ERC2771ContextUpgradeable(_trustedForwarder) {
        _disableInitializers();
    }

    function initialize(
        string memory _question,
        string memory _metadataCid,
        uint256 _closeTimestamp,
        address _collateralToken,
        address _oracleAdapter,
        bytes32 _questionId,
        address _disputeManager
    ) external initializer {
        __ReentrancyGuard_init();

        factory = msg.sender;
        marketInfo.question = _question;
        marketInfo.metadataCid = _metadataCid;
        marketInfo.closeTimestamp = _closeTimestamp;
        marketInfo.collateralToken = IERC20(_collateralToken);
        marketInfo.oracleAdapter = _oracleAdapter;
        marketInfo.questionId = _questionId;
        marketInfo.status = MarketStatus.Open;
        marketInfo.disputeManager = _disputeManager;
    }

    function resolve(bool _outcome) external onlyOracle {
        require(marketInfo.status == MarketStatus.Open, "Market not open");
        marketInfo.outcome = _outcome;
        marketInfo.status = MarketStatus.Resolved;
        marketInfo.disputeWindowEnd = block.timestamp + 24 hours; // 24h dispute window
        emit MarketResolved(_outcome);
    }

    function flagDisputed() external {
        require(
            msg.sender == marketInfo.disputeManager,
            "Only dispute manager"
        );
        require(
            marketInfo.status == MarketStatus.Resolved,
            "Market not resolved"
        );
        require(
            block.timestamp < marketInfo.disputeWindowEnd,
            "Dispute window closed"
        );
        marketInfo.status = MarketStatus.Disputed;
    }

    function resolveDispute(bool _outcome) external {
        require(
            msg.sender == marketInfo.disputeManager,
            "Only dispute manager"
        );
        require(
            marketInfo.status == MarketStatus.Disputed,
            "Market not disputed"
        );
        marketInfo.outcome = _outcome;
        marketInfo.status = MarketStatus.Resolved;
        marketInfo.disputeWindowEnd = 0; // Resolved via dispute, allow immediate claim
        emit MarketResolved(_outcome);
    }

    // Transfer logic for AMM
    mapping(address => mapping(address => uint256)) public allowanceYes;
    mapping(address => mapping(address => uint256)) public allowanceNo;

    function approve(
        address spender,
        uint256 amountYes,
        uint256 amountNo
    ) external returns (bool) {
        allowanceYes[_msgSender()][spender] = amountYes;
        allowanceNo[_msgSender()][spender] = amountNo;
        return true;
    }

    function transferShares(
        address from,
        address to,
        uint256 amountYes,
        uint256 amountNo
    ) external {
        if (_msgSender() != from) {
            require(
                allowanceYes[from][_msgSender()] >= amountYes,
                "Insufficient YES allowance"
            );
            require(
                allowanceNo[from][_msgSender()] >= amountNo,
                "Insufficient NO allowance"
            );
            allowanceYes[from][_msgSender()] -= amountYes;
            allowanceNo[from][_msgSender()] -= amountNo;
        }

        if (amountYes > 0) {
            require(yesShares[from] >= amountYes, "Insufficient YES balance");
            yesShares[from] -= amountYes;
            yesShares[to] += amountYes;
        }

        if (amountNo > 0) {
            require(noShares[from] >= amountNo, "Insufficient NO balance");
            noShares[from] -= amountNo;
            noShares[to] += amountNo;
        }
    }

    // Simple mint for MVP - in real AMM this would be more complex
    // This allows minting YES and NO shares 1:1 for 1 collateral
    function mint(uint256 amount) external nonReentrant {
        require(marketInfo.status == MarketStatus.Open, "Market not open");
        marketInfo.collateralToken.safeTransferFrom(
            _msgSender(),
            address(this),
            amount
        );
        yesShares[_msgSender()] += amount;
        noShares[_msgSender()] += amount;
        marketInfo.totalYesShares += amount;
        marketInfo.totalNoShares += amount;
    }

    // Merge YES and NO shares back to collateral
    function merge(uint256 amount) external nonReentrant {
        require(
            yesShares[_msgSender()] >= amount &&
                noShares[_msgSender()] >= amount,
            "Insufficient shares"
        );
        yesShares[_msgSender()] -= amount;
        noShares[_msgSender()] -= amount;
        marketInfo.totalYesShares -= amount;
        marketInfo.totalNoShares -= amount;
        marketInfo.collateralToken.safeTransfer(_msgSender(), amount);
    }

    function claim() external nonReentrant {
        require(
            marketInfo.status == MarketStatus.Resolved,
            "Market not resolved"
        );
        require(
            block.timestamp >= marketInfo.disputeWindowEnd,
            "Dispute window active"
        );

        uint256 payout = 0;
        if (marketInfo.outcome) {
            payout = yesShares[_msgSender()];
            yesShares[_msgSender()] = 0;
        } else {
            payout = noShares[_msgSender()];
            noShares[_msgSender()] = 0;
        }
        require(payout > 0, "Nothing to claim");
        marketInfo.collateralToken.safeTransfer(_msgSender(), payout);
        emit PayoutClaimed(_msgSender(), payout);
    }

    // Overrides for ERC2771
    function _msgSender()
        internal
        view
        override(ERC2771ContextUpgradeable)
        returns (address sender)
    {
        return ERC2771ContextUpgradeable._msgSender();
    }

    function _msgData()
        internal
        view
        override(ERC2771ContextUpgradeable)
        returns (bytes calldata)
    {
        return ERC2771ContextUpgradeable._msgData();
    }

    function _contextSuffixLength()
        internal
        view
        override(ERC2771ContextUpgradeable)
        returns (uint256)
    {
        return ERC2771ContextUpgradeable._contextSuffixLength();
    }
}
