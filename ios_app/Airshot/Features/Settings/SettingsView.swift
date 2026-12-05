import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel = SettingsViewModel()

    var body: some View {
        NavigationStack {
            List {
                // MARK: - Account Section
                Section {
                    HStack {
                        Image(systemName: "person.circle.fill")
                            .font(.title)
                            .foregroundStyle(AppColors.accentPrimary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(viewModel.userEmail)
                                .font(.headline)
                            HStack(spacing: 4) {
                                Image(systemName: viewModel.authProviderIcon)
                                    .font(.caption2)
                                Text("Signed in via \(viewModel.authProviderDisplay)")
                                    .font(.caption)
                            }
                            .foregroundStyle(AppColors.textSecondary)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Account")
                }

                // MARK: - Connect to Claude Section
                Section {
                    // Server URL
                    VStack(alignment: .leading, spacing: 6) {
                        Text("MCP Server URL")
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                        HStack {
                            Text(viewModel.mcpServerUrl)
                                .font(.system(.caption, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                viewModel.copyToClipboard(viewModel.mcpServerUrl)
                            } label: {
                                Image(systemName: viewModel.copiedField == "url" ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(viewModel.copiedField == "url" ? .green : AppColors.accentPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    // Access Token
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Access Token")
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                        HStack {
                            if viewModel.showToken {
                                Text(viewModel.accessToken)
                                    .font(.system(.caption2, design: .monospaced))
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            } else {
                                Text(String(repeating: "\u{2022}", count: 32))
                                    .font(.caption)
                                    .foregroundStyle(AppColors.textTertiary)
                            }
                            Spacer()
                            Button {
                                viewModel.showToken.toggle()
                            } label: {
                                Image(systemName: viewModel.showToken ? "eye.slash" : "eye")
                                    .foregroundStyle(AppColors.textSecondary)
                            }
                            .buttonStyle(.plain)
                            Button {
                                viewModel.copyToClipboard(viewModel.accessToken, field: "token")
                            } label: {
                                Image(systemName: viewModel.copiedField == "token" ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(viewModel.copiedField == "token" ? .green : AppColors.accentPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    // Config Snippet
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Claude Desktop Config")
                                .font(.caption)
                                .foregroundStyle(AppColors.textSecondary)
                            Spacer()
                            Button {
                                viewModel.copyToClipboard(viewModel.configSnippet, field: "config")
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: viewModel.copiedField == "config" ? "checkmark" : "doc.on.doc")
                                    Text(viewModel.copiedField == "config" ? "Copied!" : "Copy")
                                        .font(.caption)
                                }
                                .foregroundStyle(viewModel.copiedField == "config" ? .green : AppColors.accentPrimary)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(viewModel.configSnippet)
                            .font(.system(.caption2, design: .monospaced))
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppColors.backgroundTertiary)
                            .cornerRadius(8)
                    }
                    .padding(.vertical, 4)
                } header: {
                    HStack(spacing: 6) {
                        Image(systemName: "link")
                        Text("Connect to Claude")
                    }
                } footer: {
                    Text("Add this config to your Claude Desktop settings file at ~/.config/claude/claude_desktop_config.json to access your Airshot data from Claude.")
                }

                // MARK: - Instructions
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        InstructionRow(step: "1", text: "Copy the config above")
                        InstructionRow(step: "2", text: "Open Claude Desktop settings")
                        InstructionRow(step: "3", text: "Paste into the MCP servers section")
                        InstructionRow(step: "4", text: "Restart Claude Desktop")
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Setup Instructions")
                }

                // MARK: - Claude Code
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Or use Claude Code CLI:")
                            .font(.caption)
                            .foregroundStyle(AppColors.textSecondary)
                        HStack {
                            Text(viewModel.claudeCodeCommand)
                                .font(.system(.caption2, design: .monospaced))
                                .lineLimit(2)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                viewModel.copyToClipboard(viewModel.claudeCodeCommand, field: "cli")
                            } label: {
                                Image(systemName: viewModel.copiedField == "cli" ? "checkmark" : "doc.on.doc")
                                    .foregroundStyle(viewModel.copiedField == "cli" ? .green : AppColors.accentPrimary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Claude Code")
                }

                // MARK: - Sign Out
                Section {
                    Button(role: .destructive) {
                        Task { await viewModel.signOut() }
                    } label: {
                        HStack {
                            Spacer()
                            Text("Sign Out")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await viewModel.loadUserInfo()
            }
        }
    }
}

struct InstructionRow: View {
    let step: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(step)
                .font(.caption2.bold())
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(AppColors.accentPrimary)
                .clipShape(Circle())
            Text(text)
                .font(.subheadline)
        }
    }
}
