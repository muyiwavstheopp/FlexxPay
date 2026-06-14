export const FLEXXPAY_ADDRESS =
  "0xF936F5b904c633e1BF3eEE86e4620753708EA88c" as const;

export const FLEXXPAY_ABI = [
  // Read functions
  {
    name: "totalAgreements",
    type: "function",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    name: "approvedSellers",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "", type: "address" }],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    name: "registeredDevices",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "", type: "string" }],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    name: "owner",
    type: "function",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "address" }],
  },
  {
    name: "platformWallet",
    type: "function",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "address" }],
  },
  {
    name: "getAgreementCore",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [
      {
        name: "",
        type: "tuple",
        components: [
          { name: "id", type: "uint256" },
          { name: "buyer", type: "address" },
          { name: "seller", type: "address" },
          { name: "category", type: "uint8" },
          { name: "assetPrice", type: "uint256" },
          { name: "upfrontPaid", type: "uint256" },
          { name: "instalmentAmount", type: "uint256" },
          { name: "instalmentsCompleted", type: "uint256" },
          { name: "nextPaymentDue", type: "uint256" },
          { name: "createdAt", type: "uint256" },
        ],
      },
    ],
  },
  {
    name: "getAgreementState",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [
      {
        name: "",
        type: "tuple",
        components: [
          { name: "collateralLocked", type: "uint256" },
          { name: "collateralReleased", type: "bool" },
          { name: "imeiOrSerial", type: "string" },
          { name: "deviceDelivered", type: "bool" },
          { name: "lockAuthorised", type: "bool" },
          { name: "lockConfirmed", type: "bool" },
          { name: "status", type: "uint8" },
        ],
      },
    ],
  },
  {
    name: "getInstalmentDue",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [
      { name: "total", type: "uint256" },
      { name: "processingFee", type: "uint256" },
      { name: "lateFee", type: "uint256" },
      { name: "isOverdue", type: "bool" },
    ],
  },
  {
    name: "isGracePeriodExpired",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    name: "getBuyerAgreements",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "buyer", type: "address" }],
    outputs: [{ name: "", type: "uint256[]" }],
  },
  {
    name: "getSellerAgreements",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "seller", type: "address" }],
    outputs: [{ name: "", type: "uint256[]" }],
  },
  {
    name: "getEventLog",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [{ name: "", type: "string[]" }],
  },
  // Write functions
  {
    name: "createAgreement",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [
      { name: "seller", type: "address" },
      { name: "assetPrice", type: "uint256" },
      { name: "category", type: "uint8" },
      { name: "imeiOrSerial", type: "string" },
    ],
    outputs: [],
  },
  {
    name: "confirmDelivery",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "payInstalment",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "authoriseLock",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "confirmLock",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "triggerDefault",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "cancelAgreement",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "id", type: "uint256" }],
    outputs: [],
  },
  {
    name: "approveSeller",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "seller", type: "address" }],
    outputs: [],
  },
  {
    name: "revokeSeller",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "seller", type: "address" }],
    outputs: [],
  },
  {
    name: "recordTamperAlert",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [
      { name: "id", type: "uint256" },
      { name: "details", type: "string" },
    ],
    outputs: [],
  },
  {
    name: "updatePlatformWallet",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [{ name: "newWallet", type: "address" }],
    outputs: [],
  },
  {
    name: "pause",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [],
    outputs: [],
  },
  {
    name: "unpause",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [],
    outputs: [],
  },
  // Events
  {
    name: "AgreementCreated",
    type: "event",
    inputs: [
      { name: "agreementId", type: "uint256", indexed: true },
      { name: "buyer", type: "address", indexed: true },
      { name: "seller", type: "address", indexed: true },
      { name: "category", type: "uint8", indexed: false },
      { name: "assetPrice", type: "uint256", indexed: false },
      { name: "imeiOrSerial", type: "string", indexed: false },
    ],
  },
  {
    name: "InstalmentPaid",
    type: "event",
    inputs: [
      { name: "agreementId", type: "uint256", indexed: true },
      { name: "instalmentNumber", type: "uint256", indexed: false },
      { name: "amountToSeller", type: "uint256", indexed: false },
      { name: "processingFee", type: "uint256", indexed: false },
      { name: "nextPaymentDue", type: "uint256", indexed: false },
    ],
  },
  {
    name: "AgreementCompleted",
    type: "event",
    inputs: [
      { name: "agreementId", type: "uint256", indexed: true },
      { name: "collateralReleased", type: "uint256", indexed: false },
    ],
  },
  {
    name: "AgreementDefaulted",
    type: "event",
    inputs: [
      { name: "agreementId", type: "uint256", indexed: true },
      { name: "collateralTransferred", type: "uint256", indexed: false },
    ],
  },
  {
    name: "LockAuthorised",
    type: "event",
    inputs: [
      { name: "agreementId", type: "uint256", indexed: true },
      { name: "authorisedAt", type: "uint256", indexed: false },
    ],
  },
  {
    name: "SellerApproved",
    type: "event",
    inputs: [{ name: "seller", type: "address", indexed: true }],
  },
  {
    name: "SellerRevoked",
    type: "event",
    inputs: [{ name: "seller", type: "address", indexed: true }],
  },
] as const;

export const USDC_ADDRESS =
  "0x1c7D4B196Cb0C7B01d743Fbc6116a902379C7238" as const;

export const USDC_ABI = [
  {
    name: "approve",
    type: "function",
    stateMutability: "nonpayable",
    inputs: [
      { name: "spender", type: "address" },
      { name: "amount", type: "uint256" },
    ],
    outputs: [{ name: "", type: "bool" }],
  },
  {
    name: "allowance",
    type: "function",
    stateMutability: "view",
    inputs: [
      { name: "owner", type: "address" },
      { name: "spender", type: "address" },
    ],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    name: "balanceOf",
    type: "function",
    stateMutability: "view",
    inputs: [{ name: "account", type: "address" }],
    outputs: [{ name: "", type: "uint256" }],
  },
  {
    name: "decimals",
    type: "function",
    stateMutability: "view",
    inputs: [],
    outputs: [{ name: "", type: "uint8" }],
  },
] as const;