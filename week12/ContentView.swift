import SwiftUI
import Combine

// MARK: - 1. 資料模型 (Model)
struct ChatMessage: Identifiable, Codable {
    let id = UUID()
    let role: String // "user" 或 "assistant"
    let content: String
}

// MARK: - 2. 核心邏輯 (ViewModel)
@MainActor
class ChatViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var apiKey: String = ""
    @Published var isLoading: Bool = false
    
    func sendMessage(text: String) async {
        guard !text.isEmpty, !apiKey.isEmpty else { return }
        
        // 1. 將使用者的訊息加入歷史紀錄
        let userMessage = ChatMessage(role: "user", content: text)
        messages.append(userMessage)
        
        isLoading = true
        
        // 2. 設定 Groq API 請求網址 (已變更為 Groq 官方端點)
        guard let url = URL(string: "https://api.groq.com/openai/v1/chat/completions") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.addValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.addValue("application/json", forHTTPHeaderField: "Content-Type")
        
        // 3. 整合所有歷史訊息送給 LLM，讓它擁有記憶
        let apiMessages = messages.map { ["role": $0.role, "content": $0.content] }
        
        // 這裡換成 Groq 目前熱門且實用的 Llama 3.3 模型
        let body: [String: Any] = [
            "model": "llama-3.3-70b-versatile",
            "messages": apiMessages
        ]
        
        do {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            
            let (data, _) = try await URLSession.shared.data(for: request)
            
            // 4. 解析回傳的 JSON 數據 (Groq 的回傳結構與 OpenAI 相同)
            if let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let choices = json["choices"] as? [[String: Any]],
               let firstChoice = choices.first,
               let messageDict = firstChoice["message"] as? [String: Any],
               let replyContent = messageDict["content"] as? String {
                
                // 5. 將機器的回覆加入歷史紀錄
                let assistantMessage = ChatMessage(role: "assistant", content: replyContent)
                messages.append(assistantMessage)
            } else {
                // 如果解析失敗，印出 JSON 方便偵錯
                if let jsonString = String(data: data, encoding: .utf8) {
                    print("Groq API Response Error: \(jsonString)")
                }
                throw NSError(domain: "ParsingError", code: 0, userInfo: nil)
            }
        } catch {
            print("Error: \(error.localizedDescription)")
            let errorMessage = ChatMessage(role: "assistant", content: "發生錯誤，請檢查 Groq API Key、網路連線或模型名稱。")
            messages.append(errorMessage)
        }
        
        isLoading = false
    }
}

// MARK: - 3. 使用者介面 (View)
struct ContentView: View {
    @StateObject private var viewModel = ChatViewModel()
    @State private var inputText: String = ""
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // API Key 輸入欄位
                VStack(alignment: .leading, spacing: 4) {
                    Text("Groq API 設定")
                        .font(.caption)
                        .foregroundColor(.gray)
                    SecureField("請輸入您的 Groq API Key (gsk_...)", text: $viewModel.apiKey)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                }
                .padding()
                .background(Color(.systemGray6))
                
                // 聊天對話紀錄區域
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            if viewModel.messages.isEmpty {
                                VStack {
                                    Spacer()
                                    Text("⚡️ 開始與極速的 Groq AI 聊天吧！")
                                        .foregroundColor(.secondary)
                                        .frame(maxWidth: .infinity, alignment: .center)
                                        .padding(.top, 40)
                                    Spacer()
                                }
                            } else {
                                ForEach(viewModel.messages) { message in
                                    HStack {
                                        if message.role == "user" {
                                            Spacer()
                                            Text(message.content)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 10)
                                                .background(Color.blue)
                                                .foregroundColor(.white)
                                                .cornerRadius(18)
                                                .frame(maxWidth: .infinity, alignment: .trailing)
                                        } else {
                                            Text(message.content)
                                                .padding(.horizontal, 16)
                                                .padding(.vertical, 10)
                                                .background(Color(.systemGray5))
                                                .foregroundColor(.primary)
                                                .cornerRadius(18)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            Spacer()
                                        }
                                    }
                                    .id(message.id)
                                }
                            }
                        }
                        .padding()
                    }
                    // 當對話紀錄陣列數量改變時，自動平滑滾動到最底部
                    .onChange(of: viewModel.messages.count) { _ in
                        if let lastMessage = viewModel.messages.last {
                            withAnimation {
                                proxy.scrollTo(lastMessage.id, anchor: .bottom)
                            }
                        }
                    }
                }
                
                Divider()
                
                // 底部文字輸入與發送區
                HStack(spacing: 12) {
                    TextField("輸入訊息...", text: $inputText)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .disabled(viewModel.isLoading)
                    
                    if viewModel.isLoading {
                        ProgressView()
                            .frame(width: 30, height: 30)
                    } else {
                        Button(action: {
                            let textToSend = inputText
                            inputText = ""
                            Task {
                                await viewModel.sendMessage(text: textToSend)
                            }
                        }) {
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 20))
                                .foregroundColor(inputText.isEmpty || viewModel.apiKey.isEmpty ? .gray : .blue)
                        }
                        .disabled(inputText.isEmpty || viewModel.apiKey.isEmpty)
                    }
                }
                .padding()
                .background(Color(.systemBackground))
            }
            .navigationTitle("Groq 聊天機器人")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 4. 預覽畫面 (Preview)
struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
