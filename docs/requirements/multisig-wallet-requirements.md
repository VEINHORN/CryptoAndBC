# MultiSig Wallet – Initial Requirements

## 1. Overview

The project aims to implement a simple Ethereum Multi-Signature wallet that requires approval from multiple owners before executing ETH transfers.

## 2. Wallet Configuration

- The wallet must have exactly 3 owners.
- All owners must have unique Ethereum addresses.
- The confirmation threshold must be fixed at 2.
- Owners and the confirmation threshold cannot be changed after deployment.

## 3. Transaction Management

### 3.1. Submission

- Any owner can submit a transaction.
- Each transaction must contain a recipient address and ETH amount.
- Every transaction must receive a unique ID.
- The submitting owner automatically confirms the transaction.

### 3.2. Confirmation

- Any owner can confirm a pending transaction.
- Each owner can confirm a transaction only once.
- A transaction becomes executable after receiving 2 confirmations.

### 3.3. Execution

- Any owner can execute a transaction after the confirmation threshold is reached.
- Successful execution transfers the specified ETH to the recipient.
- A transaction cannot be executed more than once.
- Failed transfers must not mark the transaction as executed.

### 3.4. Revocation

- An owner can revoke their confirmation before execution.
- Revocation decreases the confirmation count.
- A transaction with fewer than 2 confirmations cannot be executed.

## 4. Security Requirements

- Only wallet owners can submit, confirm, revoke, and execute transactions.
- Duplicate owners are not allowed.
- Duplicate confirmations are not allowed.
- The zero address cannot be used as a recipient.
- The contract must prevent repeated transaction execution.
- ETH transfers must follow secure external-call patterns.

## 5. Scope Limitations

The initial implementation will not support:

- Adding or removing owners.
- Changing the confirmation threshold.
- ERC-20 token transfers.
- Transaction expiration.
- Off-chain signatures.
- Proxy upgrades or modules.

The implementation will focus exclusively on basic MultiSig functionality and secure ETH transfers.
