# pragma version 0.4.0
# pragma evm-version shanghai
"""
@title CurveXGovZkSyncRelayer
@author Curve.Fi
@license Copyright (c) Curve.Fi, 2020-2024 - all rights reserved
@custom:version 0.0.1
@notice zkSync governance message relayer
"""

version: public(constant(String[8])) = "0.0.1"

import contracts.Relayer as Relayer

initializes: Relayer


interface IBridge:
    def context() -> Context: view

struct Context:
    msgHash: bytes32  # Message hash.
    msgFrom: address  # Sender's address.
    srcChainId: uint64  # Source chain ID.


BRIDGE: public(constant(IBridge)) = IBridge()


@deploy
def __init__(_broadcaster: address, _agent_blueprint: address):
    Relayer.__init__(_broadcaster, _agent_blueprint)


exports: Relayer.__interface__


@external
def onMessageInvocation(_data: Bytes[10000]):  # TODO
    """
    @notice Call handler from Taiko bridge
    @param _data ABI encoded data of governance messages
    """
    assert msg.sender == BRIDGE.address
    context: Context = staticcall BRIDGE.context()
    assert context.msgFrom == Relayer.BROADCASTER
    assert context.srcChainId == 1

    agent: Relayer.agent_lib.Agent = empty(Relayer.agent_lib.Agent)
    messages: DynArray[Relayer.agent_lib.Message, Relayer.agent_lib.MAX_MESSAGES] = []
    agent, messages = abi_decode(
        _data,
        (Relayer.agent_lib.Agent, DynArray[Relayer.agent_lib.Message, Relayer.agent_lib.MAX_MESSAGES]),
    )
    Relayer._relay(agent, messages)
