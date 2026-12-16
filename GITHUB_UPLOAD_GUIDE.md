# Upload this project to GitHub

## Main Google Colab notebook
The main notebook is included at:
`notebooks/Main_MGNERGA.ipynb`

You can open it directly in Google Colab after uploading the repository to GitHub:
1. Open Google Colab.
2. Choose File > Open notebook > GitHub.
3. Paste your GitHub repository URL.
4. Select `notebooks/Main_MGNERGA.ipynb`.

## Recommended upload method: GitHub Desktop
The raw agriculture CSV in `data/raw/` is approximately 78 MB. GitHub's browser upload is limited to 25 MB per file, so use GitHub Desktop or Git from your computer instead.

1. Extract this ZIP file.
2. Install GitHub Desktop: https://desktop.github.com/
3. Sign in to your GitHub account.
4. In GitHub Desktop, choose File > Add local repository.
5. Select the extracted `MGNREGA_Early_Warning_GitHub_Repository` folder.
6. If prompted that it is not a Git repository, choose the option to create a repository there. Keep the existing files.
7. Review the changed files. Enter a summary such as `Add MGNREGA early warning project`.
8. Select Commit to main.
9. Choose Publish repository.
10. Choose a repository name, decide whether it should be Private or Public, and publish.

## Important before publishing
- The agriculture source CSV is large. It is below GitHub's 100 MB per-file limit, but confirm it is permitted to redistribute.
- If you do not have permission to publish source datasets, remove them from the repository before publishing and explain how authorized users can obtain them.
- Never upload passwords, Snowflake credentials, access tokens, `.env` files, or private keys.
- The notebook currently asks you to upload the final Snowflake-exported CSV when its data-loading cell runs.
