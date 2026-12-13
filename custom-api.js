// OpenAI-compatible Chat Completions. Never forward credentials across redirects.
function endpoint(config) {
    let url;
    try { url = new URL(config.customUrl.trim()); }
    catch { throw new Error('请填写完整的接口地址，包含 https:// 或 http://'); }
    if (!['https:', 'http:'].includes(url.protocol) || url.username || url.password || url.hash || url.search) {
        throw new Error('请使用不含账号、查询参数或片段的 HTTP(S) 地址');
    }
    if (!config.customModel?.trim()) throw new Error('请填写模型名称');
    url.pathname = url.pathname.replace(/\/+$/, '');
    if (!url.pathname.endsWith('/chat/completions')) {
        url.pathname = url.pathname.replace(/\/$/, '') + '/chat/completions';
    }
    return url;
}

async function complete(config, prompt) {
    const url = endpoint(config);
    const headers = { 'Content-Type': 'application/json' };
    if (config.customKey) headers.Authorization = 'Bearer ' + config.customKey;
    const body = JSON.stringify({
        model: config.customModel.trim(), stream: false,
        messages: [{ role: 'user', content: prompt }]
    });
    const http = url.protocol === 'https:' ? require('https') : require('http');
    return new Promise((resolve, reject) => {
        const req = http.request(url, { method: 'POST', headers }, res => {
            if (res.statusCode !== 200) {
                res.resume();
                const hint = { 401: '请核对密钥', 403: '无访问权限', 404: '请核对地址和模型名', 429: '请求过于频繁或额度不足' };
                return reject(new Error('HTTP ' + res.statusCode + ' · ' + (hint[res.statusCode] || '请核对接口和模型配置')));
            }
            res.setEncoding('utf8');
            let data = '';
            res.on('data', chunk => {
                data += chunk;
                if (data.length > 2000000) res.destroy(new Error('响应过大'));
            });
            res.on('error', () => reject(new Error('响应中断或过大')));
            res.on('end', () => {
                let json;
                try { json = JSON.parse(data); }
                catch { return reject(new Error('接口未返回 JSON，请检查地址')); }
                const text = json?.choices?.[0]?.message?.content;
                if (typeof text !== 'string' || !text.trim()) return reject(new Error('未收到有效回复，请确认支持 Chat Completions'));
                resolve(text.trim());
            });
        });
        const timer = setTimeout(() => req.destroy(new Error('timeout')), 60000);
        req.on('close', () => clearTimeout(timer));
        req.on('error', error => reject(new Error(error.message === 'timeout' ? '连接超时' : '请求失败，请检查网络和服务地址')));
        req.end(body);
    });
}

module.exports = { endpoint, complete };
