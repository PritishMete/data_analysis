FROM public.ecr.aws/lambda/python:3.12

COPY requirements.txt ${LAMBDA_TASK_ROOT}/requirements.txt
RUN pip install --no-cache-dir -r ${LAMBDA_TASK_ROOT}/requirements.txt --target ${LAMBDA_TASK_ROOT}

COPY . ${LAMBDA_TASK_ROOT}/

ARG BUILD_GIT_SHA=working-tree
ENV BUILD_GIT_SHA=${BUILD_GIT_SHA}

CMD ["lambda_handler.handler"]
