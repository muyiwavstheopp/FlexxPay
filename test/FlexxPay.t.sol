// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "forge-std/console.sol";
import "../src/FlexxPay.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

// ─────────────────────────────────────────────────────────────────────────────
// MOCK USDC
// ─────────────────────────────────────────────────────────────────────────────

contract MockUSDC is ERC20 {
    constructor() ERC20("USD Coin", "USDC") {}

    function decimals() public pure override returns (uint8) { return 6; }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// TEST CONTRACT
// ─────────────────────────────────────────────────────────────────────────────

contract FlexxPayTest is Test {

    FlexxPay  internal flexxpay;
    MockUSDC  internal usdc;

    address internal owner    = makeAddr("owner");
    address internal platform = makeAddr("platform");
    address internal seller   = makeAddr("seller");
    address internal buyer    = makeAddr("buyer");
    address internal stranger = makeAddr("stranger");

    uint256 internal constant ASSET_PRICE    = 1_000e6;
    uint256 internal constant TOTAL_APPROVAL = (ASSET_PRICE * 14_000) / 10_000;
    string  internal constant IMEI           = "354723110965024";

    // ─────────────────────────────────────────────────────────────────────────
    // SETUP
    // ─────────────────────────────────────────────────────────────────────────

    function setUp() public {
        vm.startPrank(owner);
        usdc     = new MockUSDC();
        flexxpay = new FlexxPay(address(usdc), platform);
        flexxpay.approveSeller(seller);
        vm.stopPrank();

        usdc.mint(buyer,    10_000e6);
        usdc.mint(stranger, 10_000e6);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // HELPERS
    // ─────────────────────────────────────────────────────────────────────────

    function _createAgreement() internal returns (uint256 id) {
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
        id = 1;
    }

    function _createAndDeliver() internal returns (uint256 id) {
        id = _createAgreement();
        vm.prank(seller);
        flexxpay.confirmDelivery(id);
    }

    function _payAllInstalments(uint256 id) internal {
        for (uint256 i = 0; i < 3; i++) {
            (uint256 due,,,) = flexxpay.getInstalmentDue(id);
            vm.startPrank(buyer);
            usdc.approve(address(flexxpay), due);
            flexxpay.payInstalment(id);
            vm.stopPrank();
            if (i < 2) vm.warp(block.timestamp + 30 days);
        }
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CONSTRUCTOR & ADMIN
    // ─────────────────────────────────────────────────────────────────────────

    function test_Constructor_SetsStateCorrectly() public view {
        assertEq(address(flexxpay.usdc()),  address(usdc));
        assertEq(flexxpay.platformWallet(), platform);
        assertEq(flexxpay.owner(),          owner);
    }

    function test_Constructor_Revert_ZeroUSDC() public {
        vm.prank(owner);
        vm.expectRevert("FlexxPay: invalid USDC address");
        new FlexxPay(address(0), platform);
    }

    function test_Constructor_Revert_ZeroPlatformWallet() public {
        vm.prank(owner);
        vm.expectRevert("FlexxPay: invalid platform wallet");
        new FlexxPay(address(usdc), address(0));
    }

    function test_ApproveSeller() public {
        address newSeller = makeAddr("newSeller");
        vm.prank(owner);
        flexxpay.approveSeller(newSeller);
        assertTrue(flexxpay.approvedSellers(newSeller));
    }

    function test_RevokeSeller() public {
        vm.prank(owner);
        flexxpay.revokeSeller(seller);
        assertFalse(flexxpay.approvedSellers(seller));
    }

    function test_ApproveSeller_Revert_NotOwner() public {
        vm.prank(stranger);
        vm.expectRevert();
        flexxpay.approveSeller(stranger);
    }

    function test_UpdatePlatformWallet() public {
        address newWallet = makeAddr("newWallet");
        vm.prank(owner);
        flexxpay.updatePlatformWallet(newWallet);
        assertEq(flexxpay.platformWallet(), newWallet);
    }

    function test_UpdatePlatformWallet_Revert_ZeroAddress() public {
        vm.prank(owner);
        vm.expectRevert("FlexxPay: zero address");
        flexxpay.updatePlatformWallet(address(0));
    }

    function test_Pause_BlocksCreateAgreement() public {
        vm.prank(owner);
        flexxpay.pause();

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert();
        flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    function test_Unpause_RestoresCreateAgreement() public {
        vm.prank(owner);
        flexxpay.pause();

        vm.prank(owner);
        flexxpay.unpause();

        _createAgreement();
        assertEq(flexxpay.totalAgreements(), 1);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CREATE AGREEMENT - HAPPY PATH
    // ─────────────────────────────────────────────────────────────────────────

    function test_CreateAgreement_StoresDataCorrectly() public {
        uint256 id = _createAgreement();

        FlexxPay.AgreementCore  memory core  = flexxpay.getAgreementCore(id);
        FlexxPay.AgreementState memory state = flexxpay.getAgreementState(id);

        assertEq(core.buyer,               buyer);
        assertEq(core.seller,              seller);
        assertEq(core.assetPrice,          ASSET_PRICE);
        assertEq(core.instalmentsCompleted, 0);
        assertEq(state.imeiOrSerial,       IMEI);
        assertFalse(state.deviceDelivered);
        assertFalse(state.lockAuthorised);
        assertTrue(state.status == FlexxPay.AgreementStatus.Active);
    }

    function test_CreateAgreement_DistributesUpfrontCorrectly() public {
        uint256 sellerBefore   = usdc.balanceOf(seller);
        uint256 platformBefore = usdc.balanceOf(platform);

        _createAgreement();

        uint256 upfront      = (ASSET_PRICE * 4000) / 10_000;
        uint256 platformFee  = (ASSET_PRICE * 300)  / 10_000;
        uint256 sellerAmount = upfront - platformFee;

        assertEq(usdc.balanceOf(seller)   - sellerBefore,   sellerAmount);
        assertEq(usdc.balanceOf(platform) - platformBefore, platformFee);
    }

    function test_CreateAgreement_LocksCollateralInContract() public {
        uint256 contractBefore = usdc.balanceOf(address(flexxpay));
        _createAgreement();
        assertEq(usdc.balanceOf(address(flexxpay)) - contractBefore, ASSET_PRICE);
    }

    function test_CreateAgreement_RegistersDevice() public {
        _createAgreement();
        assertTrue(flexxpay.registeredDevices(IMEI));
    }

    function test_CreateAgreement_EmitsEvents() public {
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);

        vm.expectEmit(true, true, true, false);
        emit FlexxPay.AgreementCreated(1, buyer, seller, FlexxPay.AssetCategory.PHONE, ASSET_PRICE, IMEI);

        flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    function test_CreateAgreement_IncrementsTotalAgreements() public {
        _createAgreement();
        assertEq(flexxpay.totalAgreements(), 1);
    }

    function test_CreateAgreement_TracksForBuyerAndSeller() public {
        _createAgreement();
        assertEq(flexxpay.getBuyerAgreements(buyer)[0],   1);
        assertEq(flexxpay.getSellerAgreements(seller)[0], 1);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CREATE AGREEMENT - REVERTS
    // ─────────────────────────────────────────────────────────────────────────

    function test_CreateAgreement_Revert_SellerNotApproved() public {
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert("FlexxPay: seller not approved");
        flexxpay.createAgreement(stranger, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    function test_CreateAgreement_Revert_BuyerIsSeller() public {
        vm.prank(owner);
        flexxpay.approveSeller(buyer);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert("FlexxPay: buyer cannot be seller");
        flexxpay.createAgreement(buyer, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    function test_CreateAgreement_Revert_ZeroPrice() public {
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert("FlexxPay: asset price is zero");
        flexxpay.createAgreement(seller, 0, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    function test_CreateAgreement_Revert_EmptyIMEI() public {
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert("FlexxPay: empty device identifier");
        flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, "");
        vm.stopPrank();
    }

    function test_CreateAgreement_Revert_DuplicateIMEI() public {
        _createAgreement();

        usdc.mint(stranger, 10_000e6);
        vm.prank(owner);
        flexxpay.approveSeller(stranger);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), TOTAL_APPROVAL);
        vm.expectRevert("FlexxPay: device already registered");
        flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, IMEI);
        vm.stopPrank();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CONFIRM DELIVERY
    // ─────────────────────────────────────────────────────────────────────────

    function test_ConfirmDelivery_SetsFlag() public {
        uint256 id = _createAgreement();
        vm.prank(seller);
        flexxpay.confirmDelivery(id);
        assertTrue(flexxpay.getAgreementState(id).deviceDelivered);
    }

    function test_ConfirmDelivery_EmitsEvent() public {
        uint256 id = _createAgreement();
        vm.prank(seller);
        vm.expectEmit(true, false, false, false);
        emit FlexxPay.DeviceDelivered(id);
        flexxpay.confirmDelivery(id);
    }

    function test_ConfirmDelivery_Revert_NotSeller() public {
        uint256 id = _createAgreement();
        vm.prank(buyer);
        vm.expectRevert("FlexxPay: caller is not the seller");
        flexxpay.confirmDelivery(id);
    }

    function test_ConfirmDelivery_Revert_AlreadyConfirmed() public {
        uint256 id = _createAndDeliver();
        vm.prank(seller);
        vm.expectRevert("FlexxPay: already confirmed");
        flexxpay.confirmDelivery(id);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PAY INSTALMENT - HAPPY PATH
    // ─────────────────────────────────────────────────────────────────────────

    function test_PayInstalment_FirstInstalment() public {
        uint256 id = _createAndDeliver();

        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;
        uint256 totalDue      = instalment + processingFee;

        uint256 sellerBefore   = usdc.balanceOf(seller);
        uint256 platformBefore = usdc.balanceOf(platform);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), totalDue);
        flexxpay.payInstalment(id);
        vm.stopPrank();

        assertEq(usdc.balanceOf(seller)   - sellerBefore,   instalment);
        assertEq(usdc.balanceOf(platform) - platformBefore, processingFee);
        assertEq(flexxpay.getAgreementCore(id).instalmentsCompleted, 1);
    }

    function test_PayInstalment_CompletesAgreementOnThird() public {
        uint256 id = _createAndDeliver();
        _payAllInstalments(id);

        FlexxPay.AgreementState memory state = flexxpay.getAgreementState(id);
        assertTrue(state.status == FlexxPay.AgreementStatus.Completed);
        assertTrue(state.collateralReleased);
        assertEq(state.collateralLocked, 0);
    }

    function test_PayInstalment_ReleasesCollateralToBuyerOnCompletion() public {
    uint256 id = _createAndDeliver();

    // Snapshot AFTER creation (upfront + collateral already deducted)
    uint256 buyerAfterCreation = usdc.balanceOf(buyer);

    _payAllInstalments(id);

    uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
    uint256 processingFee = (instalment  * 50)   / 10_000;
    uint256 totalPaid     = (instalment + processingFee) * 3;
    uint256 collateral    = ASSET_PRICE;

    // After completion: buyer paid 3 instalments but got collateral back
    int256 expectedNet = int256(collateral) - int256(totalPaid);
    int256 actualNet   = int256(usdc.balanceOf(buyer)) - int256(buyerAfterCreation);

    assertEq(actualNet, expectedNet);
}

    function test_PayInstalment_EmitsInstalmentPaid() public {
        uint256 id = _createAndDeliver();
        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), instalment + processingFee);
        vm.expectEmit(true, false, false, false);
        emit FlexxPay.InstalmentPaid(id, 1, instalment, processingFee, block.timestamp + 30 days);
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    function test_PayInstalment_EmitsAgreementCompleted() public {
        uint256 id = _createAndDeliver();

        for (uint256 i = 0; i < 2; i++) {
            (uint256 due1,,,) = flexxpay.getInstalmentDue(id);
            vm.startPrank(buyer);
            usdc.approve(address(flexxpay), due1);
            flexxpay.payInstalment(id);
            vm.stopPrank();
            vm.warp(block.timestamp + 30 days);
        }

        (uint256 due2,,,) = flexxpay.getInstalmentDue(id);
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), due2);
        vm.expectEmit(true, false, false, false);
        emit FlexxPay.AgreementCompleted(id, ASSET_PRICE);
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PAY INSTALMENT - LATE PAYMENT (within grace period)
    // ─────────────────────────────────────────────────────────────────────────

    function test_PayInstalment_LateWithinGrace_ChargesLateFee() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 3 days);

        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;
        uint256 lateFee       = (instalment  * 500)  / 10_000;
        uint256 totalDue      = instalment + processingFee + lateFee;

        uint256 platformBefore = usdc.balanceOf(platform);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), totalDue);
        flexxpay.payInstalment(id);
        vm.stopPrank();

        assertEq(usdc.balanceOf(platform) - platformBefore, processingFee + lateFee);
    }

    function test_PayInstalment_Revert_AfterGracePeriod() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;
        uint256 lateFee       = (instalment  * 500)  / 10_000;

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), instalment + processingFee + lateFee);
        vm.expectRevert("FlexxPay: grace period expired, call triggerDefault");
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // PAY INSTALMENT - REVERTS
    // ─────────────────────────────────────────────────────────────────────────

    function test_PayInstalment_Revert_DeviceNotDelivered() public {
        uint256 id = _createAgreement();
        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), instalment + processingFee);
        vm.expectRevert("FlexxPay: device not yet delivered");
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    function test_PayInstalment_Revert_NotBuyer() public {
        uint256 id = _createAndDeliver();
        vm.prank(stranger);
        vm.expectRevert("FlexxPay: caller is not the buyer");
        flexxpay.payInstalment(id);
    }

    function test_PayInstalment_Revert_AllInstalmentsPaid() public {
        uint256 id = _createAndDeliver();
        _payAllInstalments(id);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), 1_000e6);
        vm.expectRevert("FlexxPay: agreement not active");
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    // ─────────────────────────────────────────────────────────────────────────
    // DEFAULT ENFORCEMENT
    // ─────────────────────────────────────────────────────────────────────────

    function test_AuthoriseLock_ByOwnerAfterGrace() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        flexxpay.authoriseLock(id);

        assertTrue(flexxpay.getAgreementState(id).lockAuthorised);
    }

    function test_AuthoriseLock_BySellerAfterGrace() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(seller);
        flexxpay.authoriseLock(id);

        assertTrue(flexxpay.getAgreementState(id).lockAuthorised);
    }

    function test_AuthoriseLock_EmitsEvents() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        vm.expectEmit(true, false, false, false);
        emit FlexxPay.LockAuthorised(id, block.timestamp);
        flexxpay.authoriseLock(id);
    }

    function test_AuthoriseLock_Revert_GraceNotExpired() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 3 days);

        vm.prank(owner);
        vm.expectRevert("FlexxPay: grace period has not expired");
        flexxpay.authoriseLock(id);
    }

    function test_AuthoriseLock_Revert_NotAuthorised() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(stranger);
        vm.expectRevert("FlexxPay: not authorised");
        flexxpay.authoriseLock(id);
    }

    function test_AuthoriseLock_Revert_DeviceNotDelivered() public {
        uint256 id = _createAgreement();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        vm.expectRevert("FlexxPay: device not delivered");
        flexxpay.authoriseLock(id);
    }

    function test_ConfirmLock_BySeller() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        flexxpay.authoriseLock(id);

        vm.prank(seller);
        flexxpay.confirmLock(id);

        assertTrue(flexxpay.getAgreementState(id).lockConfirmed);
    }

    function test_ConfirmLock_Revert_NotAuthorised() public {
        uint256 id = _createAndDeliver();
        vm.prank(seller);
        vm.expectRevert("FlexxPay: lock not yet authorised");
        flexxpay.confirmLock(id);
    }

    function test_TriggerDefault_TransfersCollateralToSeller() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        flexxpay.authoriseLock(id);

        uint256 sellerBefore = usdc.balanceOf(seller);

        vm.prank(owner);
        flexxpay.triggerDefault(id);

        assertEq(usdc.balanceOf(seller) - sellerBefore, ASSET_PRICE);
        assertTrue(flexxpay.getAgreementState(id).status == FlexxPay.AgreementStatus.Defaulted);
    }

    function test_TriggerDefault_EmitsEvent() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        flexxpay.authoriseLock(id);

        vm.prank(owner);
        vm.expectEmit(true, false, false, true);
        emit FlexxPay.AgreementDefaulted(id, ASSET_PRICE);
        flexxpay.triggerDefault(id);
    }

    function test_TriggerDefault_Revert_LockNotAuthorised() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        vm.expectRevert("FlexxPay: lock not authorised");
        flexxpay.triggerDefault(id);
    }

    function test_TriggerDefault_Revert_NotOwner() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(owner);
        flexxpay.authoriseLock(id);

        vm.prank(stranger);
        vm.expectRevert();
        flexxpay.triggerDefault(id);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // TAMPER ALERT
    // ─────────────────────────────────────────────────────────────────────────

    function test_RecordTamperAlert_SetsLockAuthorised() public {
        uint256 id = _createAndDeliver();

        vm.prank(owner);
        flexxpay.recordTamperAlert(id, "Uninstall attempt detected");

        assertTrue(flexxpay.getAgreementState(id).lockAuthorised);
    }

    function test_RecordTamperAlert_LogsEvent() public {
        uint256 id = _createAndDeliver();
        string memory details = "Remote lock software removed";

        vm.prank(owner);
        flexxpay.recordTamperAlert(id, details);

        string[] memory log = flexxpay.getEventLog(id);
        assertEq(log[0], details);
    }

    function test_RecordTamperAlert_EmitsEvents() public {
        uint256 id = _createAndDeliver();
        string memory details = "Tamper detected";

        vm.prank(owner);
        vm.expectEmit(true, false, false, true);
        emit FlexxPay.TamperAlertRecorded(id, details, block.timestamp);
        flexxpay.recordTamperAlert(id, details);
    }

    function test_RecordTamperAlert_Revert_NotOwner() public {
        uint256 id = _createAndDeliver();
        vm.prank(stranger);
        vm.expectRevert();
        flexxpay.recordTamperAlert(id, "hack attempt");
    }

    // ─────────────────────────────────────────────────────────────────────────
    // CANCELLATION
    // ─────────────────────────────────────────────────────────────────────────

    function test_CancelAgreement_ReturnsCollateralMinusFee() public {
        uint256 id = _createAgreement();
        uint256 buyerBefore = usdc.balanceOf(buyer);

        vm.prank(buyer);
        flexxpay.cancelAgreement(id);

        uint256 cancellationFee = (ASSET_PRICE * 100) / 10_000;
        uint256 refund          = ASSET_PRICE - cancellationFee;

        assertEq(usdc.balanceOf(buyer) - buyerBefore, refund);
    }

    function test_CancelAgreement_SendsFeeToPlartform() public {
        uint256 id = _createAgreement();
        uint256 platformBefore = usdc.balanceOf(platform);

        vm.prank(buyer);
        flexxpay.cancelAgreement(id);

        uint256 cancellationFee = (ASSET_PRICE * 100) / 10_000;
        assertEq(usdc.balanceOf(platform) - platformBefore, cancellationFee);
    }

    function test_CancelAgreement_SetsStatusCancelled() public {
        uint256 id = _createAgreement();
        vm.prank(buyer);
        flexxpay.cancelAgreement(id);
        assertTrue(flexxpay.getAgreementState(id).status == FlexxPay.AgreementStatus.Cancelled);
    }

    function test_CancelAgreement_FreesDeviceIdentifier() public {
        uint256 id = _createAgreement();
        vm.prank(buyer);
        flexxpay.cancelAgreement(id);
        assertFalse(flexxpay.registeredDevices(IMEI));
    }

    function test_CancelAgreement_Revert_AfterDelivery() public {
        uint256 id = _createAndDeliver();
        vm.prank(buyer);
        vm.expectRevert("FlexxPay: device already delivered");
        flexxpay.cancelAgreement(id);
    }

    function test_CancelAgreement_Revert_AfterInstalments() public {
        uint256 id = _createAndDeliver();
        (uint256 due,,,) = flexxpay.getInstalmentDue(id);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), due);
        flexxpay.payInstalment(id);
        vm.expectRevert("FlexxPay: instalments in progress");
        flexxpay.cancelAgreement(id);
        vm.stopPrank();
    }

    function test_CancelAgreement_Revert_NotBuyer() public {
        uint256 id = _createAgreement();
        vm.prank(stranger);
        vm.expectRevert("FlexxPay: caller is not the buyer");
        flexxpay.cancelAgreement(id);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // VIEW FUNCTIONS
    // ─────────────────────────────────────────────────────────────────────────

    function test_GetInstalmentDue_ReturnsCorrectOnTime() public {
        uint256 id = _createAndDeliver();
        (uint256 total, uint256 processingFee, uint256 lateFee, bool isOverdue) =
            flexxpay.getInstalmentDue(id);

        uint256 instalment = (ASSET_PRICE * 2000) / 10_000;
        uint256 fee        = (instalment  * 50)   / 10_000;

        assertEq(total,         instalment + fee);
        assertEq(processingFee, fee);
        assertEq(lateFee,       0);
        assertFalse(isOverdue);
    }

    function test_GetInstalmentDue_ReturnsLateFeeWhenOverdue() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 1);

        (, , uint256 lateFee, bool isOverdue) = flexxpay.getInstalmentDue(id);

        uint256 instalment   = (ASSET_PRICE * 2000) / 10_000;
        uint256 expectedLate = (instalment  * 500)  / 10_000;

        assertEq(lateFee, expectedLate);
        assertTrue(isOverdue);
    }

    function test_IsGracePeriodExpired_FalseWithinGrace() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 3 days);
        assertFalse(flexxpay.isGracePeriodExpired(id));
    }

    function test_IsGracePeriodExpired_TrueAfterGrace() public {
        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);
        assertTrue(flexxpay.isGracePeriodExpired(id));
    }

    function test_GetAgreement_Revert_InvalidId() public {
        vm.expectRevert("FlexxPay: agreement does not exist");
        flexxpay.getAgreementCore(999);
    }

    // ─────────────────────────────────────────────────────────────────────────
    // FUZZ TESTS
    // ─────────────────────────────────────────────────────────────────────────

    function testFuzz_CreateAgreement_CorrectDistribution(uint256 price) public {
        price = bound(price, 10e6, 100_000e6);

        uint256 totalNeeded = (price * 14_000) / 10_000;
        usdc.mint(buyer, totalNeeded);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), totalNeeded);
        flexxpay.createAgreement(seller, price, FlexxPay.AssetCategory.PHONE, "FUZZ-IMEI-001");
        vm.stopPrank();

        FlexxPay.AgreementCore  memory core  = flexxpay.getAgreementCore(1);
        FlexxPay.AgreementState memory state = flexxpay.getAgreementState(1);

        assertEq(core.assetPrice,       price);
        assertEq(state.collateralLocked, price);
        assertEq(core.instalmentAmount, (price * 2000) / 10_000);
    }

    function testFuzz_PayInstalment_SucceedsWithinGrace(uint256 delay) public {
        delay = bound(delay, 1, 7 days - 1);

        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + delay);

        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;
        uint256 lateFee       = (instalment  * 500)  / 10_000;

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), instalment + processingFee + lateFee);
        flexxpay.payInstalment(id);
        vm.stopPrank();

        assertEq(flexxpay.getAgreementCore(id).instalmentsCompleted, 1);
    }

    function testFuzz_PayInstalment_RevertsAfterGrace(uint256 delay) public {
        delay = bound(delay, 7 days + 1, 365 days);

        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + delay);

        uint256 instalment    = (ASSET_PRICE * 2000) / 10_000;
        uint256 processingFee = (instalment  * 50)   / 10_000;
        uint256 lateFee       = (instalment  * 500)  / 10_000;

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), instalment + processingFee + lateFee);
        vm.expectRevert("FlexxPay: grace period expired, call triggerDefault");
        flexxpay.payInstalment(id);
        vm.stopPrank();
    }

    function testFuzz_Completion_CollateralAlwaysReturned(uint256 price) public {
    price = bound(price, 10e6, 50_000e6);

    uint256 upfrontAndCollateral = (price * 14_000) / 10_000;
    uint256 instalment           = (price * 2000)   / 10_000;
    uint256 processingFee        = (instalment * 50) / 10_000;
    uint256 totalInstalmentCost  = (instalment + processingFee) * 3;

    // Mint exactly what is needed: upfront + collateral + all instalments
    usdc.mint(buyer, upfrontAndCollateral + totalInstalmentCost);

    vm.startPrank(buyer);
    usdc.approve(address(flexxpay), upfrontAndCollateral);
    flexxpay.createAgreement(seller, price, FlexxPay.AssetCategory.LAPTOP, "FUZZ-SERIAL-002");
    vm.stopPrank();

    vm.prank(seller);
    flexxpay.confirmDelivery(1);

    // Snapshot AFTER creation (upfront + collateral already deducted)
    uint256 buyerAfterCreation = usdc.balanceOf(buyer);

    for (uint256 i = 0; i < 3; i++) {
        (uint256 due,,,) = flexxpay.getInstalmentDue(1);
        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), due);
        flexxpay.payInstalment(1);
        vm.stopPrank();
        if (i < 2) vm.warp(block.timestamp + 30 days);
    }

    // After completion: buyer paid 3 instalments but got collateral back
    int256 expectedNet = int256(price) - int256(totalInstalmentCost);
    int256 actualNet   = int256(usdc.balanceOf(buyer)) - int256(buyerAfterCreation);

    assertEq(actualNet, expectedNet);
}

    function testFuzz_AccessControl_RandomCallerReverts(address caller) public {
        vm.assume(caller != owner && caller != seller && caller != buyer);
        vm.assume(caller != address(0));

        uint256 id = _createAndDeliver();
        vm.warp(block.timestamp + 30 days + 8 days);

        vm.prank(caller);
        vm.expectRevert("FlexxPay: not authorised");
        flexxpay.authoriseLock(id);

        vm.prank(caller);
        vm.expectRevert("FlexxPay: caller is not the buyer");
        flexxpay.payInstalment(id);

        vm.prank(caller);
        vm.expectRevert("FlexxPay: caller is not the seller");
        flexxpay.confirmDelivery(id);
    }

    function testFuzz_MultipleAgreements_IndependentState(uint8 count) public {
        count = uint8(bound(count, 2, 10));

        uint256 totalNeeded = TOTAL_APPROVAL * count;
        usdc.mint(buyer, totalNeeded);

        vm.startPrank(buyer);
        usdc.approve(address(flexxpay), totalNeeded);

        for (uint256 i = 0; i < count; i++) {
            string memory imei = string(abi.encodePacked("IMEI-", vm.toString(i)));
            flexxpay.createAgreement(seller, ASSET_PRICE, FlexxPay.AssetCategory.PHONE, imei);
        }
        vm.stopPrank();

        assertEq(flexxpay.totalAgreements(), count);

        for (uint256 i = 1; i <= count; i++) {
            FlexxPay.AgreementCore memory core = flexxpay.getAgreementCore(i);
            assertEq(core.id,    i);
            assertEq(core.buyer, buyer);
        }
    }
}