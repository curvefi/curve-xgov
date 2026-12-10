# pragma version 0.4.0
"""
@title Curve zkSync BridgeHub Wrapper
@author CurveFi
@license MIT
@custom:version 0.0.1
"""

version: public(constant(String[8])) = "0.0.1"

import Broadcaster

initializes: Broadcaster


interface ZkSyncBridgeHub:
    def requestL2TransactionTwoBridges(request: L2TransactionRequestTwoBridgesOuter) -> bytes32: payable
    def baseToken(_chainId: uint256) -> IERC20: view
    def l2TransactionBaseCost(_chainId: uint256, _gasPrice: uint256, _l2GasLimit: uint256, _l2GasPerPubdataByteLimit: uint256) -> uint256: view


event DestinationDataUpdate:
    chain_id: indexed(uint256)
    destination_data: DestinationData


struct L2TransactionDirect:
    chainId: uint256
    mintValue: uint256
    l2Contract: address
    l2Value: uint256
    l2Calldata: Bytes[MAX_MESSAGE_RECEIVED]
    l2GasLimit: uint256
    l2GasPerPubdataByteLimit: uint256
    factoryDeps: DynArray[Bytes, ]  # TODO
    refundRecipient: address


struct DestinationData:
    base_token: IERC20
    l2_gas_limit: uint256
    l2_gas_price_limit: uint256  # (Default) Gas per Pubdata Byte Limit
    refund_recipient: address  # FeeCollector or Curve Vault
    relayer: address

struct ManualParameters:
    l2GasPerPubdataByteLimit: uint256
    refund_recipient: address  # if allowed
    gas_value: uint256  # amount in case of baseToken != ETH


ZK_SYNC_ETH_ADDRESS: constant(address) = 0x0000000000000000000000000000000000000001
MAX_MESSAGE_RECEIVED: constant(uint256) = 9400

BRIDGE_HUB: public(constant(ZkSyncBridgeHub)) = ZkSyncBridgeHub(0x303a465B659cBB0ab36eE643eA362c509EEb5213)


destination_data: public(HashMap[uint256, DestinationData])

manual_parameters: transient(ManualParameters)


@deploy
def __init__(_admins: Broadcaster.AdminSet):
    default_data: DestinationData = DestinationData(
        base_token=empty(IERC20),
        l2_gas_limit=2 * 10 ** 6,  # Create token if necessary + transfers
        l2_gas_price_limit=800,
        refund_recipient=empty(address),
    )
    self.destination_data[0] = default_data
    log DestinationDataUpdate(0, default_data)

    Broadcaster.__init__(_admins)


@internal
def _fetch_destination_data(chain_id: uint256) -> DestinationData:
    """
    @notice Try fetching default parameters if nothing set
    """
    data: DestinationData = self.destination_data[chain_id]
    if data.bridge == empty(address):
        data = self.destination_data[0]  # default
        data.base_token = staticcall BRIDGE_HUB.baseToken(chain_id)
        assert data.base_token != empty(IERC20), "baseToken not set"

        self.destination_data[chain_id] = data  # Update for future uses
        log DestinationDataUpdate(chain_id, data)
    return data


@internal
def _applied_destination_data(chain_id: uint256) -> (DestinationData, uint256):
    """
    @notice Fetch destination data and apply manual parameters
    """
    data: DestinationData = self._fetch_destination_data(chain_id)

    l2_gas_price_limit: uint256 = self.manual_parameters.l2GasPerPubdataByteLimit
    if l2_gas_price_limit > 0:
        data.l2_gas_price_limit = l2_gas_price_limit

    if data.allow_custom_refund:
        refund_recipient: address = self.manual_parameters.refund_recipient
        if refund_recipient != empty(address):
            data.refund_recipient = refund_recipient

    gas_value: uint256 = self.balance
    if data.base_token.address != ZK_SYNC_ETH_ADDRESS:
        gas_value = self.manual_parameters.gas_value
        assert extcall data.base_token.transferFrom(msg.sender, self, gas_value, default_return_value=True)
        if staticcall data.base_token.allowance(self, data.bridge) < gas_value:
            extcall data.base_token.approve(data.bridge, max_value(uint256))

    return data, gas_value


@external
def broadcast(_chain_id: uint256, _messages: DynArray[Message, MAX_MESSAGES], _destination_data: DestinationData=empty(DestinationData)):
    """
    @notice Broadcast a sequence of messages.
    @param _chain_id Chain ID of L2
    @param _messages The sequence of messages to broadcast.
    @param _destination_data Specific DestinationData (self.destination_data by default)
    """
    agent: Broadcaster.agent_lib.Agent = Broadcaster._broadcast_check(_chain_id, _messages)

    destination: DestinationData = _destination_data
    if destination.relayer == empty(address):
        destination = self.destination_data[_chain_id]
    assert destination.relayer != empty(address)

    data: DestinationData = empty(DestinationData)
    gas_value: uint256 = 0
    data, gas_value = self._applied_destination_data(_chain_id)

    if staticcall _token.allowance(self, data.bridge) < amount:
        extcall _token.approve(data.bridge, max_value(uint256))

    extcall BRIDGE_HUB.requestL2TransactionTwoBridges(
        L2TransactionRequestTwoBridgesOuter(
            chainId=_chain_id,
            mintValue=gas_value,
            l2Contract=destination.relayer,
            l2Value=0,
            l2Calldata=_abi_encode(  # relay(uint256,(address,bytes)[])
                agent,
                _messages,
                method_id=method_id("relay(uint256,(address,bytes)[])"),
            ),
            l2GasLimit=data.l2_gas_limit,
            l2GasPerPubdataByteLimit=data.l2_gas_price_limit,
            factoryDeps=,
            refundRecipient=data.refund_recipient,
        ),
        value=gas_value if data.base_token.address == ZK_SYNC_ETH_ADDRESS else 0,
    )


@view
@external
def cost(_chain_id: uint256, _basefee: uint256=block.basefee, _l2GasPerPubdataByteLimit: uint256=0) -> uint256:
    """
    @notice Cost in ETH to bridge
    """
    l2_gas_price_limit: uint256 = _l2GasPerPubdataByteLimit
    if l2_gas_price_limit == 0:
        l2_gas_price_limit = self.manual_parameters.l2GasPerPubdataByteLimit
    if l2_gas_price_limit == 0:
        l2_gas_price_limit = self.destination_data.l2_gas_price_limit
    return staticcall BRIDGE_HUB.l2TransactionBaseCost(
        _chain_id,
        _basefee,
        self.destination_data.l2_gas_limit,
        l2_gas_price_limit,
    )


@external
def set_manual_parameters(_manual_parameters: ManualParameters):
    """
    @notice Set manual parameters that will be actual within current transaction
    """
    self.manual_parameters = _manual_parameters


@external
def set_destination_data(_chain_id: uint256, _destination_data: DestinationData):
    """
    @notice Set custom destination data. In order to turn off chain id set bridge=0xdead
    """
    assert msg.sender == self.admins.ownership
    self.destination_data[_chain_id] = _destination_data
    log SetDestinationData(_chain_id, _destination_data)
