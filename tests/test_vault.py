import ape
import pytest
from eth_utils import keccak


@pytest.fixture
def vault(alice, project):
    yield project.Vault.deploy(alice.address, sender=alice)


def test_vault_constructor(alice, project, ZERO_ADDRESS):
    vault = project.Vault.deploy(alice.address, sender=alice)

    assert vault.owner() == alice
    assert vault.future_owner() == ZERO_ADDRESS


def test_vault_constructor_reverts_for_zero_owner(alice, project, ZERO_ADDRESS):
    with ape.reverts("Bad owner"):
        project.Vault.deploy(ZERO_ADDRESS, sender=alice)


def test_transfer_sends_native_asset(alice, bob, vault, NATIVE_ADDRESS):
    balance = bob.balance
    alice.transfer(vault, 10**18)

    tx = vault.transfer(NATIVE_ADDRESS, bob, 10**18, sender=alice)
    assert bob.balance == balance + 10**18 and vault.balance == 0
    assert len(tx.logs) == 1
    assert tx.logs[0]["topics"][0] == keccak(text="Withdraw(address,address,uint256)")


def test_transfer_reverts_for_invalid_caller(bob, vault, NATIVE_ADDRESS):
    with ape.reverts("Only owner"):
        vault.transfer(NATIVE_ADDRESS, bob, 10**18, sender=bob)


def test_transfer_reverts_for_zero_receiver(alice, vault, NATIVE_ADDRESS, ZERO_ADDRESS):
    alice.transfer(vault, 10**18)
    with ape.reverts("Bad receiver"):
        vault.transfer(NATIVE_ADDRESS, ZERO_ADDRESS, 10**18, sender=alice)


def test_vault_commit_transfer_ownership(alice, bob, vault):
    tx = vault.commit_transfer_ownership(bob, sender=alice)

    assert vault.future_owner() == bob
    assert vault.owner() == alice  # nothing changes until the nominee accepts
    assert len(tx.logs) == 1
    assert tx.logs[0]["topics"][0] == keccak(text="CommitOwnership(address)")


def test_vault_commit_transfer_ownership_reverts(bob, vault):
    with ape.reverts("Only owner"):
        vault.commit_transfer_ownership(bob, sender=bob)


def test_vault_accept_transfer_ownership(alice, bob, vault, ZERO_ADDRESS):
    vault.commit_transfer_ownership(bob, sender=alice)
    tx = vault.accept_transfer_ownership(sender=bob)

    assert vault.owner() == bob
    assert vault.future_owner() == ZERO_ADDRESS
    assert len(tx.logs) == 1
    assert tx.logs[0]["topics"][0] == keccak(text="TransferOwnership(address)")


def test_vault_accept_transfer_ownership_reverts(alice, bob, charlie, vault):
    # Without a nominee nobody can take the vault, the owner included.
    with ape.reverts("Only future owner"):
        vault.accept_transfer_ownership(sender=alice)

    vault.commit_transfer_ownership(bob, sender=alice)
    for account in (alice, charlie):
        with ape.reverts("Only future owner"):
            vault.accept_transfer_ownership(sender=account)


def test_vault_wrong_nominee_is_replaced(alice, bob, charlie, vault):
    vault.commit_transfer_ownership(bob, sender=alice)
    vault.commit_transfer_ownership(charlie, sender=alice)

    with ape.reverts("Only future owner"):
        vault.accept_transfer_ownership(sender=bob)
    vault.accept_transfer_ownership(sender=charlie)
    assert vault.owner() == charlie


def test_default_method_receives_ether(alice, vault):
    alice.transfer(vault, 10**18)

    assert vault.balance == 10**18


def test_default_method_reverts_with_data(alice, vault):
    with ape.reverts():
        alice.transfer(vault, 10**18, data=b"Hello")
