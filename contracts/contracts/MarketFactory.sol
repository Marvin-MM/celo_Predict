// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/metatx/ERC2771Context.sol";
import "@openzeppelin/contracts/proxy/Clones.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "./AMM.sol";

contract MarketFactory is ERC2771Context {
    using SafeERC20 for IERC20;

    address public implementation;
    address[] public allMarkets;
    address public treasury;
    uint256 public creationDeposit = 5 ether; // 5 cUSD

    event MarketCreated(
        address indexed market,
        address indexed amm,
        string question,
        address indexed creator
    );

    constructor(
        address _implementation,
        address _trustedForwarder,
        address _treasury
    ) ERC2771Context(_trustedForwarder) {
        implementation = _implementation;
        treasury = _treasury;
    }

    function createMarket(
        string memory _question,
        string memory _metadataCid,
        uint256 _closeTimestamp,
        address _collateralToken,
        address _oracleAdapter,
        bytes32 _questionId,
        address _disputeManager
    ) external returns (address, address) {
        // Collect deposit
        if (creationDeposit > 0) {
            IERC20(_collateralToken).safeTransferFrom(
                _msgSender(),
                treasury,
                creationDeposit
            );
        }

        address clone = Clones.clone(implementation);
        BinaryMarket(clone).initialize(
            _question,
            _metadataCid,
            _closeTimestamp,
            _collateralToken,
            _oracleAdapter,
            _questionId,
            _disputeManager
        );

        // Deploy AMM
        // Pass trustedForwarder to AMM
        AMM amm = new AMM(
            clone,
            _collateralToken,
            trustedForwarder(),
            treasury
        );

        allMarkets.push(clone);
        emit MarketCreated(clone, address(amm), _question, _msgSender());
        return (clone, address(amm));
    }

    function getMarketCount() external view returns (uint256) {
        return allMarkets.length;
    }
}
