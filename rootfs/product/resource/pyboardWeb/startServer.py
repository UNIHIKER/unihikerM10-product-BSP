import os
import json


config_dir="/opt/unihiker/pyboardUI/config.cfg"
config = None
languageConfig = "en.json"
#print(config)
#print(config["language"])

try:
    if os.path.isfile(config_dir):
        with open(config_dir, 'r') as settings_file:
            config = json.load(settings_file)
    if config != None:
        languageConfig_ = config.get("language", "")
        if languageConfig_ == "zh-cn.json":
            languageConfig = languageConfig_
        else:
            languageConfig = "en.json"
except Exception as e:
    print("language 0 error")
    print(e)
    

if languageConfig == "zh-cn.json":
    os.system("python /opt/unihiker/pyboardWeb/pyboardWeb_cn/startServer.py")
else:
    os.system("python /opt/unihiker/pyboardWeb/pyboardWeb_en/startServer.py")
    