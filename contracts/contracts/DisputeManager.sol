// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/metatx/ERC2771Context.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

interface IBinaryMarket {
    function flagDisputed() external;

    function resolveDispute(bool outcome) external;
}

contract DisputeManager is ERC2771Context, Ownable {
    using SafeERC20 for IERC20;

    struct Dispute {
        address raiser;
        address market;
        uint256 deposit;
        string evidenceCid;
        bool resolved;
        bool ruling; // true = uphold dispute (market result invalid), false = reject dispute
    }

    mapping(uint256 => Dispute) public disputes;
    uint256 public disputeCount;
    IERC20 public collateralToken; // Token used for staking disputes
    uint256 public disputeBond = 100 ether; // 100 cUSD

    event DisputeRaised(
        uint256 indexed disputeId,
        address indexed market,
        address indexed raiser
    );
    event DisputeResolved(uint256 indexed disputeId, bool ruling);

    constructor(
        address _collateralToken,
        address _trustedForwarder
    ) ERC2771Context(_trustedForwarder) Ownable(_msgSender()) {
        collateralToken = IERC20(_collateralToken);
    }

    function raiseDispute(address market, string memory evidenceCid) external {
        collateralToken.safeTransferFrom(
            _msgSender(),
            address(this),
            disputeBond
        );

        // Notify market to flag as disputed
        try IBinaryMarket(market).flagDisputed() {} catch Error(
            string memory reason
        ) {
            revert(reason);
        } catch {
            revert("Failed to flag market");
        }

        disputes[disputeCount] = Dispute({
            raiser: _msgSender(),
            market: market,
            deposit: disputeBond,
            evidenceCid: evidenceCid,
            resolved: false,
            ruling: false
        });

        emit DisputeRaised(disputeCount, market, _msgSender());
        disputeCount++;
    }

    // Simplified governance resolution for MVP
    // In production, this would be a DAO vote or arbitration panel
    function resolveDispute(uint256 disputeId, bool ruling) external onlyOwner {
        // Only admin/governance can call this
        // For MVP we don't have governance yet, so we'll leave it open or add Ownable
        // Adding Ownable later or assuming this contract is owned by DAO

        Dispute storage dispute = disputes[disputeId];
        require(!dispute.resolved, "Already resolved");

        dispute.resolved = true;
        dispute.ruling = ruling;

        if (ruling) {
            // Dispute upheld: Return bond + reward?
            // For MVP: Return bond
            collateralToken.safeTransfer(dispute.raiser, dispute.deposit);

            // Resolve market via interface
            try IBinaryMarket(dispute.market).resolveDispute(true) {} catch {}
        } else {
            // Dispute rejected: Slash bond (send to treasury?)
            // For MVP: Burn or keep in contract
            // Or send to owner (governance)
            collateralToken.safeTransfer(owner(), dispute.deposit);

            // Resolve market via interface
            try IBinaryMarket(dispute.market).resolveDispute(false) {} catch {}
        }

        emit DisputeResolved(disputeId, ruling);
    }

    // Overrides for ERC2771
    function _msgSender()
        internal
        view
        override(Context, ERC2771Context)
        returns (address sender)
    {
        return ERC2771Context._msgSender();
    }

    function _msgData()
        internal
        view
        override(Context, ERC2771Context)
        returns (bytes calldata)
    {
        return ERC2771Context._msgData();
    }

    function _contextSuffixLength()
        internal
        view
        override(Context, ERC2771Context)
        returns (uint256)
    {
        return ERC2771Context._contextSuffixLength();
    }
}
