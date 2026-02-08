from web3 import Web3
from eth_account import Account
import json

# --- CONFIGURATION ---
RPC_URL = "https://your-rpc-url"  # e.g., Alchemy or Infura
PRIVATE_KEY = "YOUR_PRIVATE_KEY"  # The wallet deploying the TBA
DEED_CONTRACT_ADDRESS = "0x..."   # Your InstallationDeed.sol address
CHAIN_ID = 11155111               # e.g., 1 (Mainnet), 11155111 (Sepolia)

# --- CONSTANTS (Standard ERC-6551) ---
# The global Registry contract
REGISTRY_ADDRESS = "0x000000006551c19487814612e58FE06813775758"
# The standard "Account V3" implementation (The wallet logic)
IMPLEMENTATION_ADDRESS = "0x55266d75D1a14E45727EA8119e02059239563C82"

# Minimal ABI for the Registry
REGISTRY_ABI = [
    {
        "inputs": [
            {"internalType": "address", "name": "implementation", "type": "address"},
            {"internalType": "bytes32", "name": "salt", "type": "bytes32"},
            {"internalType": "uint256", "name": "chainId", "type": "uint256"},
            {"internalType": "address", "name": "tokenContract", "type": "address"},
            {"internalType": "uint256", "name": "tokenId", "type": "uint256"}
        ],
        "name": "createAccount",
        "outputs": [{"internalType": "address", "name": "", "type": "address"}],
        "stateMutability": "nonpayable",
        "type": "function"
    }
]

def create_tba():
    w3 = Web3(Web3.HTTPProvider(RPC_URL))
    account = w3.eth.account.from_key(PRIVATE_KEY)
    
    print(f"🔌 Connected to network. Deployer: {account.address}")
    
    registry = w3.eth.contract(address=REGISTRY_ADDRESS, abi=REGISTRY_ABI)
    
    # Arguments for the Account
    salt = w3.to_bytes(hexstr="0x0000000000000000000000000000000000000000000000000000000000000000")
    token_id = 1  # The Deed is Token #1
    
    # 1. Estimate Gas (Check if it will fail)
    try:
        tx_data = registry.functions.createAccount(
            IMPLEMENTATION_ADDRESS,
            salt,
            CHAIN_ID,
            DEED_CONTRACT_ADDRESS,
            token_id
        ).build_transaction({
            'from': account.address,
            'nonce': w3.eth.get_transaction_count(account.address),
            'gasPrice': w3.eth.gas_price
        })
    except Exception as e:
        print(f"❌ Error estimating gas: {e}")
        return

    # 2. Sign & Send
    print("🚀 Deploying TBA...")
    signed_tx = w3.eth.account.sign_transaction(tx_data, PRIVATE_KEY)
    tx_hash = w3.eth.send_raw_transaction(signed_tx.raw_transaction)
    
    print(f"✅ Transaction Sent: {tx_hash.hex()}")
    
    # 3. Wait for Receipt to get the Address
    receipt = w3.eth.wait_for_transaction_receipt(tx_hash)
    
    # The registry emits an event, but we can also just compute the address deterministically
    # For simplicity, we can look at the logs or use a separate compute function.
    # But usually, explorers show the "Contract Created" or "Internal Tx" address.
    print("✨ TBA Deployed! Check Etherscan for the new contract address.")

if __name__ == "__main__":
    create_tba()
