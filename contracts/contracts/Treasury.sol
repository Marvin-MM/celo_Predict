// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract Treasury is Ownable {
    using SafeERC20 for IERC20;

    event FeeReceived(address indexed token, uint256 amount);
    event Withdrawal(address indexed token, address indexed to, uint256 amount);

    constructor() Ownable(msg.sender) {}

    // Allow receiving ETH/CELO
    receive() external payable {
        emit FeeReceived(address(0), msg.value);
    }

    // Withdraw function for Admin/DAO
    function withdraw(address token, address to, uint256 amount) external onlyOwner {
        if (token == address(0)) {
            (bool sent, ) = to.call{value: amount}("");
            require(sent, "Failed to send Ether");
        } else {
            IERC20(token).safeTransfer(to, amount);
        }
        emit Withdrawal(token, to, amount);
    }
}
