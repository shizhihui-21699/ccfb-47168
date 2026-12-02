# frozen_string_literal: true

# 模型客户端。
#
# 队内部署时，把 #complete 换成走 HTTP 的真实模型调用即可；
# 野外无网时使用 FakeModelClient —— 一个本地假应答程序，
# 用正则模拟模型把口述整理成结构化数据。
#
# 约定：无论真假模型，#complete 都返回同样的结构（Hash）：
#   {
#     "colors"   => [{ "name" => "灰", "primary" => false },
#                    { "name" => "绿", "primary" => true }],   # 主色标记
#     "structure"=> "中粒结构",
#     "texture"  => "块状构造",
#     "minerals" => [{ "name" => "石英", "pct" => 60.0 }, ...] # 百分含量
#   }
#
# 定名、颜色排序、含量合计校验都不在模型侧做，统一由 Lithology 模块
# 用确定性代码完成，保证假应答和真实模型下规则行为一致。
class FakeModelClient
  # prompt 由 Assistant 拼装，其中包含 "口述原文：..." 一行。
  # 假应答程序直接从口述原文里做模式抽取，模拟模型的结构化输出。
  def complete(prompt)
    text = prompt[/口述原文：(.+)/, 1] || prompt
    {
      "colors" => parse_colors(text),
      "structure" => (text[/([一-龥]{1,6}结构)/, 1] || "结构未描述"),
      "texture" => (text[/([一-龥]{1,6}构造)/, 1] || "构造未描述"),
      "minerals" => parse_minerals(text)
    }
  end

  private

  # 颜色：识别 "X色"，带"为主"的是主色；都没标则第一个提到的算主色。
  # 名称前可能带出口述动词（"带灰色""夹灰色"），剥掉。
  def parse_colors(text)
    found = text.scan(/([一-龥]{1,3}?)色(为主)?/).map do |name, primary|
      { "name" => name.sub(/\A[带夹呈显]/, ""), "primary" => !primary.nil? }
    end
    found.first["primary"] = true if found.any? && found.none? { |c| c["primary"] }
    found
  end

  # 矿物含量：识别 "石英60%" / "长石 30" 这类"名称+数字"组合，
  # 排除结构、构造、颜色等非矿物词。
  def parse_minerals(text)
    text.scan(/([一-龥]{1,4}?)\s*(\d+(?:\.\d+)?)\s*[％%]?/).map do |name, num|
      next if name.end_with?("结构", "构造", "色", "钻孔", "米")
      { "name" => name, "pct" => num.to_f }
    end.compact
  end
end
