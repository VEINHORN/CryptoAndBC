# MultiSigWallet — Design, Usage, and Security Analysis

This document describes the architecture, deployment, interaction workflow, security properties, and broader role of [MultiSigWallet.sol](../contracts/MultiSigWallet.sol), implemented according to [multisig-wallet-requirements.md](requirements/multisig-wallet-requirements.md).

---

## 1. Contract Design & Multi-Signature Enforcement

`MultiSigWallet` implements an immutable **2-of-3 multi-signature ETH wallet**: three unique owners are fixed at deployment, and any outgoing ETH transfer requires confirmation from at least two owners before it can be executed.

### Core Constants & Data Structures

- **`OWNER_COUNT = 3`** and **`REQUIRED_CONFIRMATIONS = 2`**: Fixed at compile time; owners and the threshold cannot be modified after deployment.
- **`owners` (`address[3] public`)** & **`isOwner` (`mapping(address => bool) public`)**: `owners` preserves the list of the three wallet owners, while `isOwner` enables $O(1)$ access-control checks in `onlyOwner`.
- **`transactions` (`Transaction[] public`)**: Stores every proposed ETH transfer. The array index serves as the unique `txId`:
  ```solidity
  struct Transaction {
      address to;
      uint256 value;
      bool executed;
      uint8 confirmations;
  }
  ```
- **`isConfirmed` (`mapping(uint256 => mapping(address => bool)) public`)**: Tracks whether a specific owner has confirmed a given `txId`, preventing duplicate confirmations and enabling revocation prior to execution.

### Multi-Signature Approval Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Pending: submitTransaction() [confirmations = 1]
    Pending --> Pending: confirmTransaction() [confirmations = 2..3]
    Pending --> Pending: revokeConfirmation() [confirmations -= 1]
    Pending --> Executed: executeTransaction() [confirmations >= 2 & ETH transfer succeeds]
    Pending --> Pending: executeTransaction() [ETH transfer fails -> reverts]
```

1. **Submission (`submitTransaction(address _to, uint256 _value)`)**:
   - Restricted to `onlyOwner` and requires `_to != address(0)`.
   - Appends a new `Transaction` with `confirmations = 1` and sets `isConfirmed[txId][msg.sender] = true` (the submitting owner automatically confirms).
   - Emits `SubmitTransaction` and `ConfirmTransaction`.
2. **Confirmation (`confirmTransaction(uint256 _txId)`)**:
   - Restricted to `onlyOwner`, `txExists(_txId)`, `notExecuted(_txId)`, and `notConfirmed(_txId)`.
   - Sets `isConfirmed[_txId][msg.sender] = true` and increments `transactions[_txId].confirmations`.
   - Emits `ConfirmTransaction`.
3. **Revocation (`revokeConfirmation(uint256 _txId)`)**:
   - Restricted to `onlyOwner`, `txExists(_txId)`, and `notExecuted(_txId)`.
   - Requires `isConfirmed[_txId][msg.sender]` to be `true` (otherwise reverts with `TxNotConfirmed`).
   - Sets `isConfirmed[_txId][msg.sender] = false` and decrements `transactions[_txId].confirmations`.
   - Emits `RevokeConfirmation`.
4. **Execution (`executeTransaction(uint256 _txId)`)**:
   - Restricted to `onlyOwner`, `nonReentrant`, `txExists(_txId)`, and `notExecuted(_txId)`.
   - Verifies `txn.confirmations >= REQUIRED_CONFIRMATIONS` (otherwise reverts with `InsufficientConfirmations`).
   - Marks `txn.executed = true` and transfers `txn.value` wei to `txn.to` via `.call{value: txn.value}("")`.
   - Emits `ExecuteTransaction`.

### Access Control, Events & Custom Errors

- **Access Control**: Every state-changing function (`submitTransaction`, `confirmTransaction`, `revokeConfirmation`, `executeTransaction`) is guarded by `onlyOwner`.
- **Events**: `Deposit`, `SubmitTransaction`, `ConfirmTransaction`, `RevokeConfirmation`, and `ExecuteTransaction` provide a complete on-chain audit trail.
- **Custom Errors**: Gas-efficient custom errors (`NotOwner`, `ZeroAddress`, `DuplicateOwner`, `TxDoesNotExist`, `TxAlreadyExecuted`, `TxAlreadyConfirmed`, `TxNotConfirmed`, `InsufficientConfirmations`, `TransferFailed`) are used throughout instead of `require` error strings.

---

## 2. Deploying and Interacting with the Contract

### Constructor Requirements

`MultiSigWallet` accepts a fixed array of 3 unique, non-zero owner addresses (`address[3] memory _owners`) and is `payable` so it can be funded at deployment:

```solidity
constructor(address[3] memory _owners) payable
```

### Hardhat 3 + `viem` Example

The repository uses Hardhat 3 with `@nomicfoundation/hardhat-toolbox-viem` (configured in [hardhat.config.ts](../hardhat.config.ts)). Below is a complete example of deploying and interacting with `MultiSigWallet`:

```ts
import { network } from "hardhat";
import { parseEther } from "viem";

const { viem } = await network.create();
const [owner1, owner2, owner3, recipient] = await viem.getWalletClients();

// 1. Deploy with 3 unique owners and 5 ETH initial balance
const wallet = await viem.deployContract(
  "MultiSigWallet",
  [[owner1.account.address, owner2.account.address, owner3.account.address]],
  { value: parseEther("5") },
);

// 2. Deposit additional ETH (triggers receive())
await owner1.sendTransaction({
  to: wallet.address,
  value: parseEther("1"),
});

// 3. Owner 1 submits a transfer of 2 ETH (auto-confirms: confirmations = 1)
await wallet.write.submitTransaction(
  [recipient.account.address, parseEther("2")],
  { account: owner1.account },
);

// 4. Owner 2 confirms (confirmations = 2, threshold met)
await wallet.write.confirmTransaction([0n], { account: owner2.account });

// Optional: Owner 2 can revoke before execution (confirmations drops back to 1)
// await wallet.write.revokeConfirmation([0n], { account: owner2.account });

// 5. Any owner can now execute transaction 0
await wallet.write.executeTransaction([0n], { account: owner3.account });

// 6. Query state
const owners = await wallet.read.getOwners();
const txCount = await wallet.read.getTransactionCount();
const [to, value, executed, confirmations] = await wallet.read.getTransaction([0n]);
```

### Running Compilation, Tests & Coverage

- **Compile**:
  ```bash
  npx hardhat compile
  ```
- **Run Solidity unit tests and TypeScript integration tests**:
  ```bash
  npx hardhat test contracts/MultiSigWallet.t.sol test/MultiSigWallet.ts
  ```
- **Run with coverage**:
  ```bash
  npx hardhat test contracts/MultiSigWallet.t.sol test/MultiSigWallet.ts --coverage
  ```

### Deploying to Sepolia

The repository is pre-configured for Sepolia (`chainId: 11155111`) in [hardhat.config.ts](../hardhat.config.ts) using Hardhat Keystore (`SEPOLIA_RPC_URL`, `SEPOLIA_PRIVATE_KEY`, `ETHERSCAN_API_KEY`) and Hardhat Ignition ([MultiSigWallet.ts](../ignition/modules/MultiSigWallet.ts)).

1. **Copy the parameters template** ([sepolia-multisig.example.json](../ignition/parameters/sepolia-multisig.example.json)) and replace the placeholder addresses with 3 unique, non-zero Sepolia addresses (control at least 2 of them to test the 2-of-3 flow):
   ```bash
   cp ignition/parameters/sepolia-multisig.example.json ignition/parameters/sepolia-multisig.json
   ```
2. **Deploy and verify on Etherscan**:
   ```bash
   npx hardhat ignition deploy ignition/modules/MultiSigWallet.ts \
     --network sepolia \
     --parameters ignition/parameters/sepolia-multisig.json \
     --verify
   ```
3. **Manual testing on Sepolia Etherscan**:
   - Open the deployed contract on `https://sepolia.etherscan.io/address/<DEPLOYED_ADDRESS>`.
   - In **Read Contract**, verify `getOwners()` and `REQUIRED_CONFIRMATIONS()` (`2`).
   - Send a small amount of Sepolia ETH to the contract address to trigger `receive()` and emit `Deposit`.
   - In **Write Contract**, connect **Owner 1** and call `submitTransaction(recipient, amountInWei)`, connect **Owner 2** and call `confirmTransaction(0)`, then call `executeTransaction(0)` from any owner.

---

## 3. Security Considerations & Addressed Vulnerabilities

| Threat / Edge Case | Mitigation in `MultiSigWallet.sol` | Verified By |
| --- | --- | --- |
| **Reentrancy on ETH transfer** | `executeTransaction` follows the **Checks-Effects-Interactions (CEI)** pattern (`txn.executed = true` before `.call{value: ...}("")`) and is additionally protected by OpenZeppelin's `ReentrancyGuard` (`nonReentrant`). | `test_ReentrancyIsBlocked` in [MultiSigWallet.t.sol](../contracts/MultiSigWallet.t.sol) |
| **Failed ETH transfer locking funds** | If `txn.to.call{value: txn.value}("")` returns `false`, `executeTransaction` reverts with `TransferFailed(_txId)`. The EVM atomically rolls back `txn.executed = true`, so the transaction is never marked executed on failure. | `test_FailedTransferDoesNotMarkExecuted` in [MultiSigWallet.t.sol](../contracts/MultiSigWallet.t.sol) |
| **Double execution / replay** | `notExecuted(_txId)` modifier rejects any call to `confirmTransaction`, `revokeConfirmation`, or `executeTransaction` once `executed == true`. | `test_ExecuteRevertsIfAlreadyExecuted`, `test_RevokeRevertsIfAlreadyExecuted` |
| **Duplicate owners at deployment** | Constructor checks `isOwner[owner]` for each of the 3 addresses and reverts with `DuplicateOwner(owner)` if repeated. | `test_ConstructorRevertsOnDuplicateOwner` |
| **Duplicate confirmations** | `notConfirmed(_txId)` modifier checks `isConfirmed[_txId][msg.sender]` and reverts with `TxAlreadyConfirmed(_txId)`. | `test_ConfirmRevertsOnDuplicateConfirmation` |
| **Zero-address errors** | Constructor rejects `address(0)` owners (`ZeroAddress()`); `submitTransaction` rejects `address(0)` recipients (`ZeroAddress()`). | `test_ConstructorRevertsOnZeroAddress`, `test_SubmitTransactionRevertsForZeroRecipient` |
| **Unauthorized access** | `onlyOwner` modifier restricts submission, confirmation, revocation, and execution strictly to the 3 registered owners (`NotOwner()`). | `test_SubmitTransactionRevertsForNonOwner`, `test_ConfirmRevertsForNonOwner`, and [MultiSigWallet.ts](../test/MultiSigWallet.ts) |
| **Execution below threshold** | `executeTransaction` checks `txn.confirmations >= REQUIRED_CONFIRMATIONS` (2), including after a confirmation has been revoked. | `test_RevokeConfirmationPreventsExecution` |

### Design & Scope Trade-Offs

- **Immutable 2-of-3 configuration**: Removing dynamic owner management and threshold updates eliminates an entire class of governance-takeover bugs, at the cost of requiring redeployment to a new wallet if an owner key is permanently lost (though 2 remaining owners can still transfer funds out to a new wallet).
- **ETH-only scope**: Restricting execution to plain ETH transfers (`txn.to.call{value: txn.value}("")` without arbitrary `bytes data`) keeps the attack surface minimal and predictable, while leaving ERC-20 transfers and arbitrary contract calls out of scope.

---

## 4. Purpose of Multi-Sig Wallets & Role in Decentralized Applications

Single-signature Externally Owned Accounts (EOAs) concentrate full control of funds or protocol privileges in a single private key. If that key is phished, leaked, or lost, assets are irreversibly compromised or frozen.

Multi-signature wallets address this by distributing authority across multiple independent keys and enforcing $M$-of-$N$ consensus on-chain:

- **Eliminating Single Points of Failure**: Compromising one key out of three is insufficient to move funds in a 2-of-3 wallet, and losing one key does not lock the wallet because the remaining two owners can still reach the threshold.
- **Shared Treasury & DAO Custody**: Teams, DAOs, and protocols use multi-sig wallets to require collective sign-off before disbursing treasury funds, enforcing accountability and an auditable on-chain trail of who proposed, confirmed, and executed each transfer.
- **Securing Privileged Protocol Operations**: In production dApps, multi-sig wallets commonly act as the `owner` or `admin` of upgradeable proxies, timelocks, and fee/parameter controllers so that no single developer or operator can unilaterally alter protocol behavior.
- **Trade-Offs**: Multi-sig governance introduces higher gas costs (one transaction per confirmation plus execution) and coordination latency compared to an EOA, making it best suited for high-value treasury movements and administrative actions rather than high-frequency user interactions.
