# pragma version 0.4.3
# pragma evm-version paris
"""
@title Vault
@author Curve Finance
@license MIT
@notice Holds the native coin and the ERC20 tokens of the DAO on a chain
@dev Built for the paris EVM: one bytecode for every chain, including those without PUSH0.
     No reentrancy lock: only the owner moves anything and there is no accounting to protect,
     and a lock would not fit the 2300 gas a plain native transfer brings to `__default__`.
@custom:kill No switch. The owner moves the assets out with `transfer`.
@custom:security The owner, the ownership agent of the chain, can send any asset anywhere.
                 Ownership changes in two steps: the new owner accepts it, so it cannot go to an
                 address that is unable to act, and a wrong nominee is replaced by committing again.
                 A native transfer forwards all gas: the receiver may be a contract wallet.
"""

from ethereum.ercs import IERC20


event Withdraw:
    token: indexed(address)
    receiver: indexed(address)
    value: uint256


event CommitOwnership:
    future_owner: indexed(address)


event TransferOwnership:
    owner: indexed(address)


NATIVE: constant(address) = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE  # stands for the native coin

owner: public(address)
future_owner: public(address)


@deploy
def __init__(_owner: address):
    """
    @param _owner The ownership agent of the chain
    """
    assert _owner != empty(address), "Bad owner"

    self.owner = _owner
    log TransferOwnership(owner=_owner)


@external
@payable
def __default__():
    """
    @notice Receive the native coin
    """
    assert len(msg.data) == 0, "Unknown method"


@external
def transfer(_token: address, _to: address, _value: uint256):
    """
    @notice Transfer an asset
    @param _token The token to transfer, or `NATIVE` for the native coin
    @param _to The receiver
    @param _value The amount to transfer
    """
    assert msg.sender == self.owner, "Only owner"
    assert _to != empty(address), "Bad receiver"

    if _token == NATIVE:
        # All gas is forwarded and a failure reverts; nothing is returned.
        raw_call(_to, b"", value=_value)
    else:
        assert extcall IERC20(_token).transfer(_to, _value, default_return_value=True)
    log Withdraw(token=_token, receiver=_to, value=_value)


@external
def commit_transfer_ownership(_future_owner: address):
    """
    @notice Nominate the next owner. Nothing changes until it accepts.
    @param _future_owner The nominee; the zero address withdraws the nomination
    """
    assert msg.sender == self.owner, "Only owner"

    self.future_owner = _future_owner
    log CommitOwnership(future_owner=_future_owner)


@external
def accept_transfer_ownership():
    """
    @notice Take the ownership. Only the nominee can call.
    """
    assert msg.sender == self.future_owner, "Only future owner"

    self.owner = msg.sender
    self.future_owner = empty(address)
    log TransferOwnership(owner=msg.sender)
