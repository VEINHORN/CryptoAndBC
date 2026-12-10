import { buildModule } from "@nomicfoundation/hardhat-ignition/modules";

export default buildModule("MultiSigWalletModule", (m) => {
  const owner1 = m.getParameter<string>("owner1");
  const owner2 = m.getParameter<string>("owner2");
  const owner3 = m.getParameter<string>("owner3");
  const initialBalance = m.getParameter<bigint>("initialBalance", 0n);

  const multiSigWallet = m.contract(
    "MultiSigWallet",
    [[owner1, owner2, owner3]],
    { value: initialBalance },
  );

  return { multiSigWallet };
});
