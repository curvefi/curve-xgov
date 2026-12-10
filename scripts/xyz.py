import click
from ape import project
from ape.cli import ConnectedProviderCommand, account_option, network_option


@click.command(cls=ConnectedProviderCommand)
@account_option()
@network_option()
@click.option("--blueprint")
def cli(account, network, blueprint):
    chain_id = project.provider.chain_id

    if chain_id not in (1,):
        relayer = project.XYZRelayer.deploy(
            blueprint,
            account,
            gas_limit=800_000,
            gas_price=project.provider.gas_price,
            sender=account,
        )
        return project.Vault.deploy(
            relayer.OWNERSHIP_AGENT(), gas_price=project.provider.gas_price, sender=account
        )
    # Broadcaster should be already deployed
