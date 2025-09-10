#!/usr/bin/env python3
"""
Script to update README badges with actual GitHub username and tokens
"""

import os
import re
import sys
from pathlib import Path

def update_badges(username, repo_name="chm2", codecov_token=None, codeclimate_id=None, dockerhub_username=None):
    """Update badge URLs in README files"""
    
    # Files to update
    readme_files = [
        "README.md",
        "chm/README.md"
    ]
    
    replacements = {
        "YOUR_GITHUB_USERNAME": username,
        "YOUR_CODECOV_TOKEN": codecov_token or "YOUR_CODECOV_TOKEN",
        "YOUR_CODECLIMATE_ID": codeclimate_id or "YOUR_CODECLIMATE_ID",
        "YOUR_DOCKERHUB_USERNAME": dockerhub_username or username,
        "catherinevee": username,  # Also replace any existing username
    }
    
    for readme_file in readme_files:
        if not os.path.exists(readme_file):
            print(f"⚠️  File not found: {readme_file}")
            continue
            
        print(f"📝 Updating {readme_file}...")
        
        with open(readme_file, 'r') as f:
            content = f.read()
        
        original_content = content
        for old, new in replacements.items():
            content = content.replace(old, new)
        
        if content != original_content:
            with open(readme_file, 'w') as f:
                f.write(content)
            print(f"✅ Updated {readme_file}")
        else:
            print(f"ℹ️  No changes needed in {readme_file}")
    
    # Update GitHub workflow files
    workflow_files = [
        ".github/workflows/ci.yml",
        ".github/workflows/cd.yml",
        ".github/dependabot.yml"
    ]
    
    for workflow_file in workflow_files:
        if os.path.exists(workflow_file):
            print(f"📝 Updating {workflow_file}...")
            
            with open(workflow_file, 'r') as f:
                content = f.read()
            
            original_content = content
            content = content.replace("YOUR_GITHUB_USERNAME", username)
            
            if content != original_content:
                with open(workflow_file, 'w') as f:
                    f.write(content)
                print(f"✅ Updated {workflow_file}")

def main():
    print("🚀 CHM Badge Configuration Tool")
    print("=" * 50)
    
    # Get GitHub username
    username = input("Enter your GitHub username: ").strip()
    if not username:
        print("❌ GitHub username is required!")
        sys.exit(1)
    
    # Optional: Get Codecov token
    print("\n📊 Codecov Setup (optional, press Enter to skip)")
    codecov_token = input("Enter your Codecov token: ").strip() or None
    
    # Optional: Get CodeClimate ID
    print("\n🎯 CodeClimate Setup (optional, press Enter to skip)")
    codeclimate_id = input("Enter your CodeClimate badge ID: ").strip() or None
    
    # Optional: Get Docker Hub username
    print("\n🐳 Docker Hub Setup (optional, press Enter to skip)")
    dockerhub_username = input(f"Enter Docker Hub username (default: {username}): ").strip() or username
    
    print("\n" + "=" * 50)
    print("📋 Configuration Summary:")
    print(f"  GitHub Username: {username}")
    print(f"  Codecov Token: {'✅ Provided' if codecov_token else '⏭️  Skipped'}")
    print(f"  CodeClimate ID: {'✅ Provided' if codeclimate_id else '⏭️  Skipped'}")
    print(f"  Docker Hub Username: {dockerhub_username}")
    print("=" * 50)
    
    confirm = input("\nProceed with updating badges? (y/n): ").strip().lower()
    if confirm != 'y':
        print("❌ Cancelled")
        sys.exit(0)
    
    print("\n🔄 Updating badge URLs...")
    update_badges(username, "chm2", codecov_token, codeclimate_id, dockerhub_username)
    
    print("\n✨ Badge update complete!")
    print("\n📌 Next steps:")
    print("1. Commit and push changes to GitHub")
    print("2. GitHub Actions badge will work immediately")
    
    if not codecov_token:
        print("3. Sign up at codecov.io and add CODECOV_TOKEN to GitHub Secrets")
    
    if not codeclimate_id:
        print("4. Sign up at codeclimate.com and get your badge ID")
    
    print("\n💡 Run 'python update_badges.py' again anytime to update configuration")

if __name__ == "__main__":
    main()