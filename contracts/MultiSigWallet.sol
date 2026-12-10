// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title MultiSigWallet
 * @notice A 2-of-3 multi-signature wallet for secure ETH transfers.
 * @dev Owners and the confirmation threshold are immutable after deployment.
 */
contract MultiSigWallet is ReentrancyGuard {
    uint256 public constant REQUIRED_CONFIRMATIONS = 2;
    uint256 public constant OWNER_COUNT = 3;

    struct Transaction {
        address to;
        uint256 value;
        bool executed;
        uint8 confirmations;
    }

    address[3] public owners;
    mapping(address => bool) public isOwner;
    Transaction[] public transactions;
    mapping(uint256 => mapping(address => bool)) public isConfirmed;

    event Deposit(address indexed sender, uint256 amount, uint256 balance);
    event SubmitTransaction(
        address indexed owner,
        uint256 indexed txId,
        address indexed to,
        uint256 value
    );
    event ConfirmTransaction(address indexed owner, uint256 indexed txId);
    event RevokeConfirmation(address indexed owner, uint256 indexed txId);
    event ExecuteTransaction(address indexed owner, uint256 indexed txId);

    error NotOwner();
    error ZeroAddress();
    error DuplicateOwner(address owner);
    error TxDoesNotExist(uint256 txId);
    error TxAlreadyExecuted(uint256 txId);
    error TxAlreadyConfirmed(uint256 txId);
    error TxNotConfirmed(uint256 txId);
    error InsufficientConfirmations(uint256 txId, uint256 current, uint256 required);
    error TransferFailed(uint256 txId);

    modifier onlyOwner() {
        if (!isOwner[msg.sender]) revert NotOwner();
        _;
    }

    modifier txExists(uint256 _txId) {
        if (_txId >= transactions.length) revert TxDoesNotExist(_txId);
        _;
    }

    modifier notExecuted(uint256 _txId) {
        if (transactions[_txId].executed) revert TxAlreadyExecuted(_txId);
        _;
    }

    modifier notConfirmed(uint256 _txId) {
        if (isConfirmed[_txId][msg.sender]) revert TxAlreadyConfirmed(_txId);
        _;
    }

    /**
     * @notice Initializes the wallet with 3 unique non-zero owner addresses.
     * @param _owners Array of exactly 3 unique owner addresses.
     */
    constructor(address[3] memory _owners) payable {
        for (uint256 i = 0; i < OWNER_COUNT; i++) {
            address owner = _owners[i];
            if (owner == address(0)) revert ZeroAddress();
            if (isOwner[owner]) revert DuplicateOwner(owner);

            isOwner[owner] = true;
            owners[i] = owner;
        }
    }

    /**
     * @notice Allows the wallet to receive ETH deposits.
     */
    receive() external payable {
        emit Deposit(msg.sender, msg.value, address(this).balance);
    }

    /**
     * @notice Proposes a new ETH transfer and automatically confirms it for the submitter.
     * @param _to Recipient address (must be non-zero).
     * @param _value Amount of ETH (in wei) to transfer.
     * @return txId Unique ID of the newly submitted transaction.
     */
    function submitTransaction(address _to, uint256 _value)
        external
        onlyOwner
        returns (uint256 txId)
    {
        if (_to == address(0)) revert ZeroAddress();

        txId = transactions.length;
        transactions.push(
            Transaction({
                to: _to,
                value: _value,
                executed: false,
                confirmations: 1
            })
        );
        isConfirmed[txId][msg.sender] = true;

        emit SubmitTransaction(msg.sender, txId, _to, _value);
        emit ConfirmTransaction(msg.sender, txId);
    }

    /**
     * @notice Confirms a pending transaction.
     * @param _txId ID of the transaction to confirm.
     */
    function confirmTransaction(uint256 _txId)
        external
        onlyOwner
        txExists(_txId)
        notExecuted(_txId)
        notConfirmed(_txId)
    {
        isConfirmed[_txId][msg.sender] = true;
        transactions[_txId].confirmations += 1;

        emit ConfirmTransaction(msg.sender, _txId);
    }

    /**
     * @notice Revokes the caller's confirmation on a pending transaction.
     * @param _txId ID of the transaction to revoke confirmation for.
     */
    function revokeConfirmation(uint256 _txId)
        external
        onlyOwner
        txExists(_txId)
        notExecuted(_txId)
    {
        if (!isConfirmed[_txId][msg.sender]) revert TxNotConfirmed(_txId);

        isConfirmed[_txId][msg.sender] = false;
        transactions[_txId].confirmations -= 1;

        emit RevokeConfirmation(msg.sender, _txId);
    }

    /**
     * @notice Executes a transaction that has reached the required confirmation threshold.
     * @param _txId ID of the transaction to execute.
     */
    function executeTransaction(uint256 _txId)
        external
        onlyOwner
        nonReentrant
        txExists(_txId)
        notExecuted(_txId)
    {
        Transaction storage txn = transactions[_txId];
        if (txn.confirmations < REQUIRED_CONFIRMATIONS) {
            revert InsufficientConfirmations(
                _txId,
                txn.confirmations,
                REQUIRED_CONFIRMATIONS
            );
        }

        // Checks-Effects-Interactions: mark executed before external call;
        // if the transfer fails, reverting rolls back this state change.
        txn.executed = true;

        (bool success, ) = txn.to.call{value: txn.value}("");
        if (!success) revert TransferFailed(_txId);

        emit ExecuteTransaction(msg.sender, _txId);
    }

    /**
     * @notice Returns the list of all 3 wallet owners.
     */
    function getOwners() external view returns (address[3] memory) {
        return owners;
    }

    /**
     * @notice Returns the total number of submitted transactions.
     */
    function getTransactionCount() external view returns (uint256) {
        return transactions.length;
    }

    /**
     * @notice Returns details of a specific transaction.
     * @param _txId ID of the transaction.
     */
    function getTransaction(uint256 _txId)
        external
        view
        txExists(_txId)
        returns (address to, uint256 value, bool executed, uint8 confirmations)
    {
        Transaction storage txn = transactions[_txId];
        return (txn.to, txn.value, txn.executed, txn.confirmations);
    }
}
