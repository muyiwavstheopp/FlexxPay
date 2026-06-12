// SPDX-License-Identifier: MIT
pragma solidity 0.8.24;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/access/Ownable.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import "@openzeppelin/contracts/utils/Pausable.sol";

/**
 * @title FlexxPay
 * @notice Decentralised hire-purchase platform for phones & laptops.
 *         Payment structure: 40% upfront -> asset delivered -> 3 x 20% instalments.
 *         Collateral equal to asset value is locked at agreement creation.
 *         Remote-lock enforcement is authorised on-chain after the 7-day grace period.
 */
contract FlexxPay is Ownable, ReentrancyGuard, Pausable {
    using SafeERC20 for IERC20;

    // -------------------------------------------------------------------------
    // CONSTANTS
    // -------------------------------------------------------------------------

    uint256 public constant UPFRONT_BPS         = 4000;  // 40%
    uint256 public constant INSTALMENT_BPS       = 2000;  // 20% each
    uint256 public constant INSTALMENT_COUNT     = 3;
    uint256 public constant PLATFORM_FEE_BPS     = 300;   // 3% on upfront
    uint256 public constant PROCESSING_FEE_BPS   = 50;    // 0.5% per instalment
    uint256 public constant LATE_FEE_BPS         = 500;   // 5% on overdue instalment
    uint256 public constant GRACE_PERIOD         = 7 days;
    uint256 public constant INSTALMENT_INTERVAL  = 30 days;
    uint256 private constant BPS_DENOMINATOR     = 10_000;

    // -------------------------------------------------------------------------
    // TYPES
    // -------------------------------------------------------------------------

    enum AssetCategory { PHONE, LAPTOP }

    enum AgreementStatus {
        Active,
        Completed,
        Defaulted,
        Cancelled
    }

    /// @dev Calculation helper — keeps createAgreement stack depth safe
    struct AgreementAmounts {
        uint256 upfront;
        uint256 platformFee;
        uint256 sellerUpfront;
        uint256 instalment;
        uint256 collateral;
    }

    /// @dev Immutable agreement identifiers and financial schedule
    struct AgreementCore {
        uint256 id;
        address buyer;
        address seller;
        AssetCategory category;
        uint256 assetPrice;
        uint256 upfrontPaid;
        uint256 instalmentAmount;
        uint256 instalmentsCompleted;
        uint256 nextPaymentDue;
        uint256 createdAt;
    }

    /// @dev Mutable agreement state and device tracking
    struct AgreementState {
        uint256 collateralLocked;
        bool    collateralReleased;
        string  imeiOrSerial;
        bool    deviceDelivered;
        bool    lockAuthorised;
        bool    lockConfirmed;
        AgreementStatus status;
    }

    // -------------------------------------------------------------------------
    // STATE
    // -------------------------------------------------------------------------

    IERC20  public immutable usdc;
    address public platformWallet;

    uint256 private _nextAgreementId = 1;

    mapping(uint256 => AgreementCore)  public agreementCore;
    mapping(uint256 => AgreementState) public agreementState;
    mapping(address => uint256[])      public buyerAgreements;
    mapping(address => uint256[])      public sellerAgreements;
    mapping(address => bool)           public approvedSellers;
    mapping(string  => bool)           public registeredDevices;
    mapping(uint256 => string[])       private _eventLog;

    // -------------------------------------------------------------------------
    // EVENTS
    // -------------------------------------------------------------------------

    event AgreementCreated(
        uint256 indexed agreementId,
        address indexed buyer,
        address indexed seller,
        AssetCategory   category,
        uint256         assetPrice,
        string          imeiOrSerial
    );
    event UpfrontPaid(uint256 indexed agreementId, uint256 amountToSeller, uint256 platformFee);
    event CollateralLocked(uint256 indexed agreementId, address indexed buyer, uint256 amount);
    event DeviceDelivered(uint256 indexed agreementId);
    event InstalmentPaid(
        uint256 indexed agreementId,
        uint256 instalmentNumber,
        uint256 amountToSeller,
        uint256 processingFee,
        uint256 nextPaymentDue
    );
    event GracePeriodExpired(uint256 indexed agreementId, uint256 expiredAt);
    event LockAuthorised(uint256 indexed agreementId, uint256 authorisedAt);
    event LockConfirmed(uint256 indexed agreementId, uint256 confirmedAt);
    event UnlockAuthorised(uint256 indexed agreementId, uint256 unlockedAt);
    event TamperAlertRecorded(uint256 indexed agreementId, string details, uint256 recordedAt);
    event AgreementDefaulted(uint256 indexed agreementId, uint256 collateralTransferred);
    event AgreementCompleted(uint256 indexed agreementId, uint256 collateralReleased);
    event AgreementCancelled(uint256 indexed agreementId, uint256 refundAmount);
    event SellerApproved(address indexed seller);
    event SellerRevoked(address indexed seller);
    event PlatformWalletUpdated(address indexed newWallet);

    // -------------------------------------------------------------------------
    // MODIFIERS
    // -------------------------------------------------------------------------

    modifier agreementExists(uint256 id) {
        require(id > 0 && id < _nextAgreementId, "FlexxPay: agreement does not exist");
        _;
    }

    modifier onlyBuyer(uint256 id) {
        require(agreementCore[id].buyer == msg.sender, "FlexxPay: caller is not the buyer");
        _;
    }

    modifier onlySeller(uint256 id) {
        require(agreementCore[id].seller == msg.sender, "FlexxPay: caller is not the seller");
        _;
    }

    modifier onlyActive(uint256 id) {
        require(agreementState[id].status == AgreementStatus.Active, "FlexxPay: agreement not active");
        _;
    }

    // -------------------------------------------------------------------------
    // CONSTRUCTOR
    // -------------------------------------------------------------------------

    constructor(address _usdc, address _platformWallet) Ownable(msg.sender) {
        require(_usdc != address(0),           "FlexxPay: invalid USDC address");
        require(_platformWallet != address(0), "FlexxPay: invalid platform wallet");
        usdc           = IERC20(_usdc);
        platformWallet = _platformWallet;
    }

    // -------------------------------------------------------------------------
    // ADMIN
    // -------------------------------------------------------------------------

    function approveSeller(address seller) external onlyOwner {
        approvedSellers[seller] = true;
        emit SellerApproved(seller);
    }

    function revokeSeller(address seller) external onlyOwner {
        approvedSellers[seller] = false;
        emit SellerRevoked(seller);
    }

    function updatePlatformWallet(address newWallet) external onlyOwner {
        require(newWallet != address(0), "FlexxPay: zero address");
        platformWallet = newWallet;
        emit PlatformWalletUpdated(newWallet);
    }

    function pause()   external onlyOwner { _pause(); }
    function unpause() external onlyOwner { _unpause(); }

    // -------------------------------------------------------------------------
    // CREATE AGREEMENT
    // -------------------------------------------------------------------------

    /**
     * @notice Buyer opens a hire-purchase agreement and pays 40% upfront
     *         plus locks 100% of asset price as collateral in USDC.
     *
     * Buyer must approve this contract for (assetPrice * 1.4) in USDC before calling.
     */
    function createAgreement(
        address         seller,
        uint256         assetPrice,
        AssetCategory   category,
        string calldata imeiOrSerial
    )
        external
        nonReentrant
        whenNotPaused
    {
        require(approvedSellers[seller],          "FlexxPay: seller not approved");
        require(seller != msg.sender,             "FlexxPay: buyer cannot be seller");
        require(assetPrice > 0,                   "FlexxPay: asset price is zero");
        require(bytes(imeiOrSerial).length > 0,   "FlexxPay: empty device identifier");
        require(!registeredDevices[imeiOrSerial], "FlexxPay: device already registered");

        AgreementAmounts memory amt;
        amt.upfront       = (assetPrice * UPFRONT_BPS)      / BPS_DENOMINATOR;
        amt.platformFee   = (assetPrice * PLATFORM_FEE_BPS) / BPS_DENOMINATOR;
        amt.sellerUpfront = amt.upfront - amt.platformFee;
        amt.instalment    = (assetPrice * INSTALMENT_BPS)   / BPS_DENOMINATOR;
        amt.collateral    = assetPrice;

        usdc.safeTransferFrom(msg.sender, address(this), amt.upfront + amt.collateral);
        usdc.safeTransfer(seller,         amt.sellerUpfront);
        usdc.safeTransfer(platformWallet, amt.platformFee);

        registeredDevices[imeiOrSerial] = true;

        uint256 id = _nextAgreementId++;

        AgreementCore storage core   = agreementCore[id];
        AgreementState storage state = agreementState[id];

        core.id                   = id;
        core.buyer                = msg.sender;
        core.seller               = seller;
        core.category             = category;
        core.assetPrice           = assetPrice;
        core.upfrontPaid          = amt.upfront;
        core.instalmentAmount     = amt.instalment;
        core.instalmentsCompleted = 0;
        core.nextPaymentDue       = block.timestamp + INSTALMENT_INTERVAL;
        core.createdAt            = block.timestamp;

        state.collateralLocked    = amt.collateral;
        state.collateralReleased  = false;
        state.imeiOrSerial        = imeiOrSerial;
        state.deviceDelivered     = false;
        state.lockAuthorised      = false;
        state.lockConfirmed       = false;
        state.status              = AgreementStatus.Active;

        buyerAgreements[msg.sender].push(id);
        sellerAgreements[seller].push(id);

        emit AgreementCreated(id, msg.sender, seller, category, assetPrice, imeiOrSerial);
        emit UpfrontPaid(id, amt.sellerUpfront, amt.platformFee);
        emit CollateralLocked(id, msg.sender, amt.collateral);
    }

    // -------------------------------------------------------------------------
    // CONFIRM DELIVERY
    // -------------------------------------------------------------------------

    function confirmDelivery(uint256 id)
        external
        agreementExists(id)
        onlySeller(id)
        onlyActive(id)
    {
        AgreementState storage state = agreementState[id];
        require(!state.deviceDelivered, "FlexxPay: already confirmed");
        state.deviceDelivered = true;
        emit DeviceDelivered(id);
    }

    // -------------------------------------------------------------------------
    // PAY INSTALMENT
    // -------------------------------------------------------------------------

    /**
     * @notice Buyer pays one instalment (20% + 0.5% processing fee).
     *         Late payments within the grace period incur a 5% late fee.
     *         Final instalment completes the agreement and releases collateral.
     */
    function payInstalment(uint256 id)
        external
        nonReentrant
        whenNotPaused
        agreementExists(id)
        onlyBuyer(id)
        onlyActive(id)
    {
        AgreementCore  storage core  = agreementCore[id];
        AgreementState storage state = agreementState[id];

        require(state.deviceDelivered,                        "FlexxPay: device not yet delivered");
        require(core.instalmentsCompleted < INSTALMENT_COUNT, "FlexxPay: all instalments paid");

        uint256 processingFee = (core.instalmentAmount * PROCESSING_FEE_BPS) / BPS_DENOMINATOR;
        uint256 totalDue      = core.instalmentAmount + processingFee;

        bool overdue = block.timestamp > core.nextPaymentDue;
        if (overdue) {
            require(
                block.timestamp <= core.nextPaymentDue + GRACE_PERIOD,
                "FlexxPay: grace period expired, call triggerDefault"
            );
            uint256 lateFee = (core.instalmentAmount * LATE_FEE_BPS) / BPS_DENOMINATOR;
            totalDue      += lateFee;
            processingFee += lateFee;
        }

        usdc.safeTransferFrom(msg.sender, address(this), totalDue);
        usdc.safeTransfer(core.seller,    core.instalmentAmount);
        usdc.safeTransfer(platformWallet, processingFee);

        core.instalmentsCompleted++;
        uint256 instalmentNumber = core.instalmentsCompleted;

        if (overdue && state.lockAuthorised) {
            state.lockAuthorised = false;
            emit UnlockAuthorised(id, block.timestamp);
        }

        if (core.instalmentsCompleted == INSTALMENT_COUNT) {
            _completeAgreement(id);
            emit InstalmentPaid(id, instalmentNumber, core.instalmentAmount, processingFee, 0);
        } else {
            core.nextPaymentDue = block.timestamp + INSTALMENT_INTERVAL;
            emit InstalmentPaid(id, instalmentNumber, core.instalmentAmount, processingFee, core.nextPaymentDue);
        }
    }

    // -------------------------------------------------------------------------
    // DEFAULT ENFORCEMENT
    // -------------------------------------------------------------------------

    /**
     * @notice Platform or seller calls this after the 7-day grace period.
     *         Emits LockAuthorised -- backend listens and sends remote-lock command.
     */
    function authoriseLock(uint256 id)
        external
        agreementExists(id)
        onlyActive(id)
    {
        AgreementCore  storage core  = agreementCore[id];
        AgreementState storage state = agreementState[id];

        require(msg.sender == owner() || msg.sender == core.seller, "FlexxPay: not authorised");
        require(state.deviceDelivered, "FlexxPay: device not delivered");
        require(!state.lockAuthorised, "FlexxPay: lock already authorised");
        require(
            block.timestamp > core.nextPaymentDue + GRACE_PERIOD,
            "FlexxPay: grace period has not expired"
        );

        state.lockAuthorised = true;
        emit GracePeriodExpired(id, core.nextPaymentDue + GRACE_PERIOD);
        emit LockAuthorised(id, block.timestamp);
    }

    /// @notice Seller confirms device is physically locked.
    function confirmLock(uint256 id)
        external
        agreementExists(id)
        onlySeller(id)
        onlyActive(id)
    {
        AgreementState storage state = agreementState[id];
        require(state.lockAuthorised, "FlexxPay: lock not yet authorised");
        require(!state.lockConfirmed, "FlexxPay: lock already confirmed");
        state.lockConfirmed = true;
        emit LockConfirmed(id, block.timestamp);
    }

    /**
     * @notice Platform finalises default. Collateral transferred to seller.
     */
    function triggerDefault(uint256 id)
        external
        onlyOwner
        nonReentrant
        agreementExists(id)
        onlyActive(id)
    {
        AgreementCore  storage core  = agreementCore[id];
        AgreementState storage state = agreementState[id];

        require(state.lockAuthorised, "FlexxPay: lock not authorised");
        require(
            block.timestamp > core.nextPaymentDue + GRACE_PERIOD,
            "FlexxPay: grace period has not expired"
        );

        uint256 collateral       = state.collateralLocked;
        state.status             = AgreementStatus.Defaulted;
        state.collateralLocked   = 0;
        state.collateralReleased = true;

        usdc.safeTransfer(core.seller, collateral);
        _logEvent(id, "Agreement defaulted - collateral transferred to seller");
        emit AgreementDefaulted(id, collateral);
    }

    // -------------------------------------------------------------------------
    // TAMPER ALERT (ORACLE)
    // -------------------------------------------------------------------------

    /**
     * @notice Backend oracle calls this when uninstall attempt is detected.
     *         Records event immutably and immediately re-authorises lock.
     */
    function recordTamperAlert(uint256 id, string calldata details)
        external
        onlyOwner
        agreementExists(id)
        onlyActive(id)
    {
        agreementState[id].lockAuthorised = true;
        _logEvent(id, details);
        emit TamperAlertRecorded(id, details, block.timestamp);
        emit LockAuthorised(id, block.timestamp);
    }

    // -------------------------------------------------------------------------
    // CANCELLATION
    // -------------------------------------------------------------------------

    /**
     * @notice Buyer cancels before device delivery and before first instalment.
     *         Collateral returned minus 1% cancellation fee. Upfront is non-refundable.
     */
    function cancelAgreement(uint256 id)
        external
        nonReentrant
        agreementExists(id)
        onlyBuyer(id)
        onlyActive(id)
    {
        AgreementCore  storage core  = agreementCore[id];
        AgreementState storage state = agreementState[id];

        require(core.instalmentsCompleted == 0, "FlexxPay: instalments in progress");
        require(!state.deviceDelivered,         "FlexxPay: device already delivered");

        uint256 collateral      = state.collateralLocked;
        uint256 cancellationFee = (collateral * 100) / BPS_DENOMINATOR;
        uint256 refund          = collateral - cancellationFee;

        state.status             = AgreementStatus.Cancelled;
        state.collateralLocked   = 0;
        state.collateralReleased = true;

        registeredDevices[state.imeiOrSerial] = false;

        usdc.safeTransfer(core.buyer,     refund);
        usdc.safeTransfer(platformWallet, cancellationFee);

        emit AgreementCancelled(id, refund);
    }

    // -------------------------------------------------------------------------
    // INTERNAL
    // -------------------------------------------------------------------------

    function _completeAgreement(uint256 id) internal {
        AgreementCore  storage core  = agreementCore[id];
        AgreementState storage state = agreementState[id];

        state.status             = AgreementStatus.Completed;
        uint256 collateral       = state.collateralLocked;
        state.collateralLocked   = 0;
        state.collateralReleased = true;

        usdc.safeTransfer(core.buyer, collateral);
        _logEvent(id, "Agreement completed - collateral released to buyer");
        emit AgreementCompleted(id, collateral);
        emit UnlockAuthorised(id, block.timestamp);
    }

    function _logEvent(uint256 id, string memory entry) internal {
        _eventLog[id].push(entry);
    }

    // -------------------------------------------------------------------------
    // VIEW FUNCTIONS
    // -------------------------------------------------------------------------

    function getAgreementCore(uint256 id)
        external
        view
        agreementExists(id)
        returns (AgreementCore memory)
    {
        return agreementCore[id];
    }

    function getAgreementState(uint256 id)
        external
        view
        agreementExists(id)
        returns (AgreementState memory)
    {
        return agreementState[id];
    }

    function getBuyerAgreements(address buyer)
        external
        view
        returns (uint256[] memory)
    {
        return buyerAgreements[buyer];
    }

    function getSellerAgreements(address seller)
        external
        view
        returns (uint256[] memory)
    {
        return sellerAgreements[seller];
    }

    function getEventLog(uint256 id)
        external
        view
        agreementExists(id)
        returns (string[] memory)
    {
        return _eventLog[id];
    }

    function getInstalmentDue(uint256 id)
        external
        view
        agreementExists(id)
        returns (uint256 total, uint256 processingFee, uint256 lateFee, bool isOverdue)
    {
        AgreementCore storage core = agreementCore[id];
        processingFee = (core.instalmentAmount * PROCESSING_FEE_BPS) / BPS_DENOMINATOR;
        isOverdue     = block.timestamp > core.nextPaymentDue;
        lateFee       = isOverdue ? (core.instalmentAmount * LATE_FEE_BPS) / BPS_DENOMINATOR : 0;
        total         = core.instalmentAmount + processingFee + lateFee;
    }

    function isGracePeriodExpired(uint256 id)
        external
        view
        agreementExists(id)
        returns (bool)
    {
        return block.timestamp > agreementCore[id].nextPaymentDue + GRACE_PERIOD;
    }

    function totalAgreements() external view returns (uint256) {
        return _nextAgreementId - 1;
    }
}