import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { parseEther } from "viem";

import { network } from "hardhat";

describe("MultiSigWallet", async function () {
  const { viem, networkHelpers } = await network.create();
  const [owner1, owner2, owner3, nonOwner, recipient] =
    await viem.getWalletClients();

  async function deployWalletFixture() {
    const wallet = await viem.deployContract(
      "MultiSigWallet",
      [
        [
          owner1.account.address,
          owner2.account.address,
          owner3.account.address,
        ],
      ],
      { value: parseEther("5") },
    );

    return { wallet };
  }

  it("Should execute the full submit -> confirm -> revoke -> confirm -> execute flow", async function () {
    const { wallet } = await networkHelpers.loadFixture(deployWalletFixture);
    const amount = parseEther("1.5");

    // 1. owner1 submits (auto-confirms)
    await viem.assertions.emitWithArgs(
      wallet.write.submitTransaction([recipient.account.address, amount], {
        account: owner1.account,
      }),
      wallet,
      "SubmitTransaction",
      [owner1.account.address, 0n, recipient.account.address, amount],
    );

    let tx = await wallet.read.getTransaction([0n]);
    assert.equal(tx[3], 1); // confirmations == 1

    // 2. owner2 confirms -> reaches threshold of 2
    await viem.assertions.emitWithArgs(
      wallet.write.confirmTransaction([0n], { account: owner2.account }),
      wallet,
      "ConfirmTransaction",
      [owner2.account.address, 0n],
    );

    // 3. owner2 revokes -> drops back to 1, execution must revert
    await viem.assertions.emitWithArgs(
      wallet.write.revokeConfirmation([0n], { account: owner2.account }),
      wallet,
      "RevokeConfirmation",
      [owner2.account.address, 0n],
    );

    await viem.assertions.revertWithCustomError(
      wallet.write.executeTransaction([0n], { account: owner1.account }),
      wallet,
      "InsufficientConfirmations",
    );

    // 4. owner3 confirms -> reaches threshold of 2
    await wallet.write.confirmTransaction([0n], { account: owner3.account });

    // 5. owner2 executes -> transfers ETH to recipient
    await viem.assertions.balancesHaveChanged(
      wallet.write.executeTransaction([0n], { account: owner2.account }),
      [
        { address: wallet.address, amount: -amount },
        { address: recipient.account.address, amount: amount },
      ],
    );

    tx = await wallet.read.getTransaction([0n]);
    assert.equal(tx[2], true); // executed == true
  });

  it("Should emit ExecuteTransaction when executing a confirmed transaction", async function () {
    const { wallet } = await networkHelpers.loadFixture(deployWalletFixture);

    await wallet.write.submitTransaction(
      [recipient.account.address, parseEther("1")],
      { account: owner1.account },
    );
    await wallet.write.confirmTransaction([0n], { account: owner2.account });

    await viem.assertions.emitWithArgs(
      wallet.write.executeTransaction([0n], { account: owner3.account }),
      wallet,
      "ExecuteTransaction",
      [owner3.account.address, 0n],
    );
  });

  it("Should emit Deposit when receiving ETH", async function () {
    const { wallet } = await networkHelpers.loadFixture(deployWalletFixture);
    const depositAmount = parseEther("2");

    await viem.assertions.emitWithArgs(
      nonOwner.sendTransaction({
        to: wallet.address,
        value: depositAmount,
      }),
      wallet,
      "Deposit",
      [nonOwner.account.address, depositAmount, parseEther("7")],
    );
  });

  it("Should block non-owners from submitting, confirming, revoking, and executing", async function () {
    const { wallet } = await networkHelpers.loadFixture(deployWalletFixture);

    await viem.assertions.revertWithCustomError(
      wallet.write.submitTransaction(
        [recipient.account.address, parseEther("1")],
        { account: nonOwner.account },
      ),
      wallet,
      "NotOwner",
    );

    await wallet.write.submitTransaction(
      [recipient.account.address, parseEther("1")],
      { account: owner1.account },
    );

    await viem.assertions.revertWithCustomError(
      wallet.write.confirmTransaction([0n], { account: nonOwner.account }),
      wallet,
      "NotOwner",
    );

    await viem.assertions.revertWithCustomError(
      wallet.write.revokeConfirmation([0n], { account: nonOwner.account }),
      wallet,
      "NotOwner",
    );

    await wallet.write.confirmTransaction([0n], { account: owner2.account });

    await viem.assertions.revertWithCustomError(
      wallet.write.executeTransaction([0n], { account: nonOwner.account }),
      wallet,
      "NotOwner",
    );
  });
});
